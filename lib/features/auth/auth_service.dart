import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_pecha/core/brand/app_id.dart';
import 'package:flutter_pecha/core/brand/brand.dart';
import 'package:flutter_pecha/core/storage/storage_keys.dart';
import 'package:flutter_pecha/core/utils/app_logger.dart';
import 'package:flutter_pecha/env.dart';
import 'package:flutter_pecha/features/auth/data/session/auth_token_api.dart';
import 'package:flutter_pecha/features/auth/data/session/firebase_sign_in.dart';
import 'package:flutter_pecha/features/auth/data/session/guest_device_key_store.dart';
import 'package:flutter_pecha/features/auth/data/session/legacy_auth0_cleanup.dart';
import 'package:flutter_pecha/features/auth/data/session/session_token_store.dart';
import 'package:flutter_pecha/features/auth/domain/entities/account_names.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Headers of the sign-in token client, which the backend also reads the app
/// ID from.
@visibleForTesting
Map<String, String> tokenClientHeaders({String appId = Brand.id}) => {
  'Content-Type': 'application/json',
  'Accept': 'application/json',
  ...appIdHeaders(appId),
};

/// Sign-in and the session.
///
/// Firebase Authentication (Google, Apple, phone) proves who the person is.
/// Its ID token is exchanged at `POST /auth/firebase/exchange` for the
/// backend's own access and refresh tokens, and those are the session from
/// then on: the access token is the API bearer, and the refresh token gets a
/// new one from `POST /auth/refresh-token`. Firebase is not asked again until
/// the next sign-in.
///
/// A guest has an account too (`POST /auth/guest`, named by a key made once on
/// the device). Its tokens are the session like any other, so requests, the
/// refresh and live updates work for guests unchanged. When the backend
/// refuses a guest's refresh, the device key brings the guest back. Signing in
/// sends the guest's token along, and the backend moves what they did to the
/// account.
class AuthService {
  AuthService._internal();
  static final AuthService _instance = AuthService._internal();
  static AuthService get instance => _instance;

  /// A separate instance wired to fakes.
  @visibleForTesting
  AuthService.forTesting({
    required SessionTokenStore store,
    required AuthTokenApi api,
    required FirebaseSignIn signIn,
    LegacyAuth0Cleanup? legacyCleanup,
    GuestDeviceKeyStore? guestKeys,
  }) : _store = store,
       _api = api,
       _signIn = signIn,
       _legacyCleanup = legacyCleanup,
       _guestKeys = guestKeys;

  final _logger = AppLogger('AuthService');

  SessionTokenStore? _store;
  AuthTokenApi? _api;
  FirebaseSignIn? _signIn;
  LegacyAuth0Cleanup? _legacyCleanup;
  GuestDeviceKeyStore? _guestKeys;

  bool _isInitialized = false;

  /// Minimum lifetime (seconds) an access token must have left before it is
  /// renewed ahead of a request. Matches the buffer in [isJwtExpired].
  static const int _kMinTokenTtlSeconds = 120;

  /// Ceiling for one refresh call.
  static const Duration _kRefreshTimeout = Duration(seconds: 20);

  /// Runs before a guest's sign-in is exchanged, while the guest's session
  /// still works. The exchange revokes that session, and an account that
  /// already exists has another user id, so what this phone still holds for
  /// the guest (mala counts not yet sent) must go out first. Set by
  /// AuthNotifier; best effort, and never stops the sign-in.
  Future<void> Function()? beforeGuestSignIn;

  /// Ceiling for [beforeGuestSignIn], so a slow network does not hold up
  /// the sign-in.
  @visibleForTesting
  Duration beforeGuestSignInTimeout = const Duration(seconds: 5);

  // SharedPreferences keys for guest mode
  static const String _guestModeKey = StorageKeys.isGuestMode;
  static const String _guestAccountKey = StorageKeys.isGuestAccount;

  /// Sign-in methods, as stored under [StorageKeys.signInMethod] and sent to
  /// analytics.
  static const String methodGoogle = 'google';
  static const String methodApple = 'apple';
  static const String methodPhone = 'phone';
  static const String methodEmail = 'email';

  /// [AuthException.code]: no account has this email and password.
  static const String invalidCredentialsCode = 'invalid_credentials';

  /// [AuthException.code]: an account with this email already exists.
  static const String emailTakenCode = 'email_taken';

  /// [AuthException.code]: the backend refused the new password.
  static const String weakPasswordCode = 'weak_password';

  /// [AuthException.code]: the account signs in with Google, Apple or phone,
  /// so it has no password to reset.
  static const String noPasswordCode = 'no_password';

  /// [AuthException.code]: nothing is stored, so there is no session.
  static const String noSessionCode = 'no_session';

  /// [AuthException.code]: the backend answered 401 to the refresh token
  /// (expired, revoked, or the account is gone). The session is over.
  static const String refreshRejectedCode = 'refresh_rejected';

  /// [AuthException.code]: the backend refused the refresh with another 4xx.
  /// Terminal only where we know we are online, see [isTokenRenewalFailed].
  static const String refreshRefusedCode = 'refresh_refused';

  /// [AuthException.code]: the person closed the sign-in sheet.
  static const String cancelledCode = 'cancelled';

  /// [AuthException.code]: a new guest needs a name.
  static const String guestNameRequiredCode = 'guest_name_required';

  /// [AuthException.code]: too many guests were made from this network
  /// lately. [AuthException.retryAfter] says how long to wait.
  static const String tooManyGuestSignupsCode = 'too_many_guest_signups';

  /// One refresh at a time: every caller shares the call in flight.
  Future<String>? _inflightRefresh;

  /// Bumped on every login and logout, so a refresh that began under one
  /// session can neither store its token in the next nor clear it.
  int _sessionGeneration = 0;

  /// Bumped when a sign-in starts or the session ends. An exchange that
  /// answers under another value belongs to an attempt the person has left
  /// (started another sign-in, signed out), and is dropped instead of
  /// becoming the session.
  int _loginAttempt = 0;

  /// The session an SMS code is becoming, by verification id. On Android it
  /// can come from Firebase reading the SMS and from the typed code at the
  /// same moment; both take this one exchange instead of racing two.
  final _phoneSessions = <String, Future<SessionTokens>>{};

  /// Verification ids whose code the person typed in. That sign-in hands
  /// the session to the code screen, so the automatic one does not as well.
  final _typedPhoneCodes = <String>{};

  /// True once, after [initialize] removed an Auth0 session from an earlier
  /// build. See [takeLegacySessionRemoved].
  bool _legacySessionRemoved = false;

  /// True once, after a guest signed in to an account that already existed.
  /// See [takeGuestMergedIntoAccount].
  bool _guestMergedIntoAccount = false;

  /// In-flight [initialize], shared so concurrent callers run it once.
  Future<void>? _initializing;

  Future<void> initialize() {
    if (_isInitialized) return Future.value();
    return _initializing ??= _doInitialize().whenComplete(
      () => _initializing = null,
    );
  }

  Future<void> _doInitialize() async {
    // Before anything reads the session, so an old Auth0 login is gone.
    _legacySessionRemoved =
        await (_legacyCleanup ??= LegacyAuth0CleanupImpl()).run();
    _isInitialized = true;
  }

  // Built on first use rather than in [initialize]: a sign-out can run before
  // it (the Android fresh-install clear) and must still reach the store.
  SessionTokenStore get _tokens => _store ??= SecureSessionTokenStore();

  FirebaseSignIn get _firebase => _signIn ??= FirebaseSignInImpl();

  GuestDeviceKeyStore get _deviceKeys =>
      _guestKeys ??= SecureGuestDeviceKeyStore();

  AuthTokenApi get _tokenApi =>
      _api ??= AuthTokenApi(
        Dio(
          BaseOptions(
            baseUrl: Env.apiBaseUrl,
            connectTimeout: const Duration(seconds: 15),
            sendTimeout: const Duration(seconds: 15),
            receiveTimeout: const Duration(seconds: 15),
            headers: tokenClientHeaders(),
          ),
        ),
      );

  /// Whether the last sign-in was a guest's into an account that already
  /// existed, so the backend added what the guest did to it. Reads true once,
  /// for the note that says so. A guest who became a new account keeps their
  /// user id, and there is nothing to say.
  bool takeGuestMergedIntoAccount() {
    final merged = _guestMergedIntoAccount;
    _guestMergedIntoAccount = false;
    return merged;
  }

  /// Whether [initialize] signed out an Auth0 session left by an earlier
  /// build. Reads true once, so the caller can drop that account's identity.
  bool takeLegacySessionRemoved() {
    final removed = _legacySessionRemoved;
    _legacySessionRemoved = false;
    return removed;
  }

  // ========== Sign-in ==========

  Future<SessionTokens> loginWithGoogle() =>
      _login(methodGoogle, () => _firebase.signInWithGoogle());

  Future<SessionTokens> loginWithApple() =>
      _login(methodApple, () => _firebase.signInWithApple());

  /// Sends an SMS code to [phoneNumber] (E.164). Returns how to continue, or
  /// the session when Android verified the number without a code.
  Future<PhoneLoginStart> requestPhoneCode(
    String phoneNumber, {
    int? resendToken,
  }) async {
    try {
      await initialize();
      final attempt = ++_loginAttempt;
      _forgetPhoneCodes();
      final start = await _firebase.verifyPhoneNumber(
        phoneNumber,
        resendToken: resendToken,
      );
      switch (start) {
        case PhoneVerificationCodeSent():
          return PhoneLoginStart.codeSent(
            verificationId: start.verificationId,
            resendToken: start.resendToken,
            autoSignIn: _autoSignIn(
              start.verificationId,
              start.autoVerified,
              attempt,
            ),
          );
        case PhoneVerificationAutoVerified():
          return PhoneLoginStart.signedIn(
            await _exchange(methodPhone, start.proof, attempt: attempt),
          );
      }
    } catch (e) {
      throw _loginFailure(methodPhone, e);
    }
  }

  /// Android can read the SMS code itself. When it does, finish the sign-in
  /// without the person typing anything. Completes with null when that did
  /// not happen, or when the person got there first by typing the code (the
  /// attempt has moved on) or left.
  Future<SessionTokens?> _autoSignIn(
    String verificationId,
    Future<FirebaseProof?>? autoVerified,
    int attempt,
  ) async {
    if (autoVerified == null) return null;
    final proof = await autoVerified;
    if (proof == null) return null;
    try {
      final tokens = await _phoneSession(
        verificationId,
        () => _exchange(methodPhone, proof, attempt: attempt),
      );
      // The code was typed in meanwhile: that sign-in hands the session over.
      if (_typedPhoneCodes.contains(verificationId)) return null;
      return tokens;
    } catch (e) {
      _logger.warning('Automatic phone sign-in did not finish: $e');
      return null;
    }
  }

  /// The person left the code screen, or went back to change the number.
  /// An automatic sign-in Android may still finish for that attempt is
  /// dropped: they chose not to go on with it.
  void cancelPhoneSignIn() {
    _loginAttempt++;
    _forgetPhoneCodes();
  }

  void _forgetPhoneCodes() {
    _phoneSessions.clear();
    _typedPhoneCodes.clear();
  }

  /// Finishes a phone sign-in with the code from the SMS. When Android has
  /// already started signing in with the same code, this waits for that
  /// sign-in instead of using the code a second time.
  Future<SessionTokens> loginWithPhoneCode({
    required String verificationId,
    required String smsCode,
  }) async {
    _typedPhoneCodes.add(verificationId);
    final running = _phoneSessions[verificationId];
    if (running != null) {
      try {
        return await running;
      } catch (e) {
        throw _loginFailure(methodPhone, e);
      }
    }
    return _phoneSession(
      verificationId,
      () => _login(
        methodPhone,
        () => _firebase.signInWithSmsCode(
          verificationId: verificationId,
          smsCode: smsCode,
        ),
      ),
    );
  }

  /// The exchange already running (or done) for [verificationId], or a new
  /// one from [signIn]. A failed one is forgotten, so a mistyped code can be
  /// followed by the right one.
  Future<SessionTokens> _phoneSession(
    String verificationId,
    Future<SessionTokens> Function() signIn,
  ) {
    final running = _phoneSessions[verificationId];
    if (running != null) return running;
    final session = signIn();
    _phoneSessions[verificationId] = session;
    unawaited(
      session.then<void>(
        (_) {},
        onError: (Object _) {
          if (identical(_phoneSessions[verificationId], session)) {
            _phoneSessions.remove(verificationId);
          }
        },
      ),
    );
    return session;
  }

  Future<SessionTokens> _login(
    String method,
    Future<FirebaseProof> Function() signIn,
  ) async {
    try {
      await initialize();
      final attempt = ++_loginAttempt;
      final proof = await signIn();
      return await _exchange(method, proof, attempt: attempt);
    } catch (e) {
      throw _loginFailure(method, e);
    }
  }

  Future<SessionTokens> _exchange(
    String method,
    FirebaseProof proof, {
    required int attempt,
  }) async {
    // A guest signing in keeps what they did as a guest. The token is had
    // first, renewed if need be, so what is sent before the exchange goes
    // out on a session that works; without one there is nothing to send.
    var guestToken = await _guestTokenForSignIn();
    _throwIfLeft(attempt);
    if (guestToken != null) {
      await _runBeforeGuestSignIn();
      _throwIfLeft(attempt);
      // A request of the send may have renewed the guest's session, or found
      // the guest gone; the exchange carries the token as it is now.
      guestToken = await _guestTokenForSignIn();
      _throwIfLeft(attempt);
    }
    SessionTokens tokens;
    try {
      tokens = await _exchangeOnce(
        proof,
        firstName: proof.firstName,
        lastName: proof.lastName,
        guestToken: guestToken,
      );
    } on ProfileNamesRequiredException {
      // A new account, and the provider did not share a first and last name
      // (phone never does). Nobody is asked for one mid sign-in: the missing
      // part is filled in, and the account's owner names it afterwards, in
      // onboarding or Edit profile.
      //
      // Only on this second try: an existing account must not be handed a
      // made-up name the backend might act on.
      _throwIfLeft(attempt);
      final names = AccountNames.complete(proof.firstName, proof.lastName);
      tokens = await _exchangeOnce(
        proof,
        firstName: names.first,
        lastName: names.last,
        guestToken: guestToken,
      );
    }
    _throwIfLeft(attempt);
    await _startSession(tokens, method, guestToken: guestToken);
    return tokens;
  }

  /// Stores [tokens] as the session of an account that signed in with
  /// [method]. [guestToken] is the guest token the sign-in carried, if any.
  Future<void> _startSession(
    SessionTokens tokens,
    String method, {
    String? guestToken,
  }) async {
    // Start the new session *before* storing it, so a refresh that began
    // under the old one cannot overwrite or clear the tokens saved here.
    _sessionGeneration++;
    await _tokens.write(tokens);
    // At once, not when the app is done signing in: a launch that found the
    // flag beside the account's tokens would renew them as a guest's, fail,
    // and sign the account out.
    await _clearGuestAccountFlag();
    // The backend deleted the guest's device key when it took the guest in.
    // Only then: a guest whose token could not be sent still exists there,
    // and the key brings them back.
    if (guestToken != null) await _forgetDeviceKey();
    // Only when both ids were read: an id that cannot be read shows nothing.
    final guestId = guestToken == null ? null : _jwtSubject(guestToken);
    final accountId = _jwtSubject(tokens.accessToken);
    _guestMergedIntoAccount =
        guestId != null && accountId != null && guestId != accountId;
    await _saveSignInMethod(method);
    _logger.info('Signed in with $method; session tokens stored');
  }

  // ========== Email and password ==========

  /// Signs in with an email and password: the website's account, not
  /// Firebase's. Studio's author login is a different one.
  Future<SessionTokens> loginWithEmail({
    required String email,
    required String password,
  }) => _passwordLogin((api) async {
    final typed = email.trim();
    try {
      return await api.loginWithPassword(email: typed, password: password);
    } on AuthApiException catch (e) {
      // The backend matches the email exactly. Accounts made here are stored
      // in lower case, so one typed with a capital (a keyboard capitalising
      // the first letter) is tried that way too.
      final lower = typed.toLowerCase();
      if (e.statusCode != 404 || lower == typed) rethrow;
      return api.loginWithPassword(email: lower, password: password);
    }
  });

  /// Makes an account that signs in with [email] and [password], and signs
  /// it in. Like the website, it works at once: the email is not verified.
  Future<SessionTokens> registerWithEmail({
    required String firstName,
    String? lastName,
    required String email,
    required String password,
  }) {
    // The backend wants both names; a single one stands for both.
    final names = AccountNames.complete(firstName, lastName);
    return _passwordLogin(
      (api) => api.registerWithPassword(
        firstName: names.first,
        lastName: names.last,
        // Google and Apple accounts hold their email in lower case, and the
        // backend matches emails exactly: kept the same, so it is one
        // person's address however it was typed.
        email: email.trim().toLowerCase(),
        password: password,
      ),
      registering: true,
    );
  }

  /// Emails a link for a new password. Completes once the backend took the
  /// request, or found no account for [email] (said the same way, so the
  /// screen does not tell who has an account). An [AuthException] with
  /// [noPasswordCode] when the account signs in with Google, Apple or phone.
  Future<void> requestPasswordReset(String email) async {
    final typed = email.trim();
    try {
      try {
        await _tokenApi.requestPasswordReset(typed);
      } on AuthApiException catch (e) {
        final lower = typed.toLowerCase();
        if (e.statusCode != 404 || lower == typed) rethrow;
        await _tokenApi.requestPasswordReset(lower);
      }
    } on AuthApiException catch (e) {
      if (e.statusCode == 404) return;
      if (e.statusCode == 400) {
        throw AuthException(
          'The account has no password',
          code: noPasswordCode,
        );
      }
      throw _loginFailure(methodEmail, e);
    } catch (e) {
      throw _loginFailure(methodEmail, e);
    }
  }

  /// An email sign-in. A guest's data cannot move to the account yet: the
  /// backend's email calls take no `guest_token`. What the phone still holds
  /// for the guest is sent to the guest first, and the device key is kept,
  /// so the guest is still there to come back to.
  Future<SessionTokens> _passwordLogin(
    Future<SessionTokens> Function(AuthTokenApi api) signIn, {
    bool registering = false,
  }) async {
    try {
      await initialize();
      final attempt = ++_loginAttempt;
      if (await isGuestAccount()) {
        await _runBeforeGuestSignIn();
        _throwIfLeft(attempt);
      }
      final SessionTokens tokens;
      try {
        tokens = await signIn(_tokenApi);
      } on AuthApiException catch (e) {
        throw _passwordFailure(e, registering: registering) ?? e;
      }
      _throwIfLeft(attempt);
      await _startSession(tokens, methodEmail);
      return tokens;
    } catch (e) {
      throw _loginFailure(methodEmail, e);
    }
  }

  /// The backend's answer to an email sign-in, as the reason to show; null
  /// for one with nothing particular to say.
  AuthException? _passwordFailure(
    AuthApiException e, {
    required bool registering,
  }) {
    if (registering) {
      if (e.statusCode == 409) {
        return AuthException(
          'Email already has an account',
          code: emailTakenCode,
        );
      }
      if (e.statusCode == 400 && (e.detail ?? '').contains('Password')) {
        return AuthException('Password refused', code: weakPasswordCode);
      }
      return null;
    }
    // Unknown email (404) and wrong password (401) say the same, so the
    // screen does not tell who has an account.
    if (e.statusCode == 404 || e.statusCode == 401) {
      return AuthException(
        'Wrong email or password',
        code: invalidCredentialsCode,
      );
    }
    return null;
  }

  Future<void> _runBeforeGuestSignIn() async {
    final before = beforeGuestSignIn;
    if (before == null) return;
    try {
      await before().timeout(beforeGuestSignInTimeout);
    } catch (e) {
      _logger.warning('Sending guest data before sign-in failed: $e');
    }
  }

  Future<void> _forgetDeviceKey() async {
    try {
      await _deviceKeys.clear();
    } catch (e) {
      _logger.warning('Failed to forget the guest device key: $e');
    }
  }

  /// One exchange, asked again once when the backend answers 409
  /// `ACCOUNT_TAKEN_DURING_SIGN_IN`: the guest's email or phone was taken by
  /// another account meanwhile, and the second try merges into that one.
  Future<SessionTokens> _exchangeOnce(
    FirebaseProof proof, {
    String? firstName,
    String? lastName,
    String? guestToken,
  }) async {
    Future<SessionTokens> exchange() => _tokenApi.exchangeFirebaseToken(
      firebaseToken: proof.idToken,
      firstName: firstName,
      lastName: lastName,
      guestToken: guestToken,
    );
    try {
      return await exchange();
    } on AuthApiException catch (e) {
      if (e.statusCode != 409 ||
          e.detail != AuthTokenApi.accountTakenDuringSignIn) {
        rethrow;
      }
      _logger.info('Account taken during sign-in; exchanging once more');
      return exchange();
    }
  }

  /// The guest's access token, renewed when it is about to expire, or null
  /// when no guest is signed in or it cannot be had. A missing or stale one
  /// only means nothing is carried over: the sign-in goes ahead.
  Future<String?> _guestTokenForSignIn() async {
    if (!await isGuestAccount()) return null;
    try {
      return await getValidAccessToken();
    } catch (e) {
      _logger.warning('No guest token for the sign-in; nothing carried: $e');
      return null;
    }
  }

  /// The exchange answered for an attempt the person has already left.
  void _throwIfLeft(int attempt) {
    if (attempt == _loginAttempt) return;
    throw AuthException('Login was cancelled by user', code: cancelledCode);
  }

  /// Shown in Settings ("Signed in with Google"). The backend's tokens do not
  /// say which provider was used, so it is remembered here.
  Future<void> _saveSignInMethod(String method) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(StorageKeys.signInMethod, method);
      // Outlives sign-out: marks the "Last used" button next time.
      await prefs.setString(StorageKeys.lastSignInMethod, method);
    } catch (e) {
      _logger.warning('Failed to remember the sign-in method: $e');
    }
  }

  /// One readable [AuthException] per failure. The text reaches analytics as
  /// `reason_detail`, so it names the cause and carries no token or number.
  AuthException _loginFailure(String method, Object error) {
    if (error is AuthException) return error;
    if (error is FirebaseSignInException) {
      if (error.isCancelled) {
        _logger.info('Sign-in with $method was cancelled by user');
        return AuthException(
          'Login was cancelled by user',
          code: cancelledCode,
        );
      }
      _logger.warning('Firebase sign-in with $method failed: ${error.code}');
      if (error.code == FirebaseSignInException.notConfigured) {
        return AuthException('Login is not configured', code: error.code);
      }
      // The provider's own words, e.g. Google's "[16] Account reauth
      // failed": the code alone does not say what went wrong.
      final detail = error.message?.trim() ?? '';
      return AuthException(
        detail.isEmpty
            ? 'Sign-in failed (${error.code})'
            : 'Sign-in failed (${error.code}): $detail',
        code: error.code,
      );
    }
    if (error is ProfileNamesRequiredException) {
      // Refused again with names filled in: nothing more the app can add.
      _logger.warning('Exchange for $method still asks for names');
      return AuthException('Sign-in was refused (HTTP 422)', code: 'http_422');
    }
    if (error is AuthApiException) {
      _logger.warning('Exchange for $method failed: $error');
      if (error.statusCode == 400 &&
          error.detail == AuthTokenApi.guestNameRequired) {
        return AuthException(
          'A new guest needs a name',
          code: guestNameRequiredCode,
        );
      }
      if (error.statusCode == 429 &&
          error.detail == AuthTokenApi.tooManyGuestSignups) {
        return AuthException(
          'Too many guests from this network',
          code: tooManyGuestSignupsCode,
          retryAfter: error.retryAfter,
        );
      }
      return AuthException(
        'Sign-in was refused (HTTP ${error.statusCode})',
        code: 'http_${error.statusCode}',
      );
    }
    if (error is DioException ||
        error is SocketException ||
        error is TimeoutException) {
      _logger.warning('Network error during $method sign-in: $error');
      return AuthException('Network error during login', code: 'network');
    }
    _logger.error('Unexpected login error for $method', error);
    return AuthException('An unexpected error occurred during login');
  }

  // ========== Session ==========

  /// The stored session, with the access token renewed first when it is
  /// about to expire. Throws an [AuthException] the callers classify with
  /// [isSessionPermanentlyLost]; anything else is a failure worth retrying.
  Future<SessionTokens> getCredentials() async {
    final tokens = await _readSession();
    if (!isJwtExpired(tokens.accessToken)) return tokens;
    final accessToken = await _refresh();
    return tokens.withAccessToken(accessToken);
  }

  /// API bearer, renewed ahead of the request when within
  /// [_kMinTokenTtlSeconds] of expiry.
  Future<String?> getValidAccessToken() async {
    final tokens = await _readSession();
    if (!isJwtExpired(tokens.accessToken)) return tokens.accessToken;
    return _refresh();
  }

  /// Reactive 401 path: the server refused the current access token, so get
  /// a new one whatever its expiry says.
  Future<String?> forceRefreshAccessToken() => _refresh();

  Future<SessionTokens> _readSession() async {
    final tokens = await _tokens.read();
    if (tokens == null) {
      throw AuthException('No session', code: noSessionCode);
    }
    return tokens;
  }

  /// All concurrent callers (the request path and the 401 path, across every
  /// Dio client) share one call.
  Future<String> _refresh() {
    final inflight = _inflightRefresh;
    if (inflight != null) return inflight;
    late final Future<String> tracked;
    tracked = _runRefresh().whenComplete(() {
      if (identical(_inflightRefresh, tracked)) _inflightRefresh = null;
    });
    _inflightRefresh = tracked;
    return tracked;
  }

  Future<String> _runRefresh() async {
    final generation = _sessionGeneration;
    final tokens = await _readSession();
    final String accessToken;
    try {
      accessToken = await _tokenApi
          .refreshAccessToken(tokens.refreshToken)
          .timeout(_kRefreshTimeout);
    } on AuthApiException catch (e) {
      // The person signed out or in again while this was on the wire, so the
      // answer is about a session that has ended. Reported as rejected or
      // refused, it would end the new one too: the reactive 401 path signs
      // out on those codes.
      if (generation != _sessionGeneration) {
        throw AuthException('Session changed during refresh');
      }
      if (e.statusCode == 401 && await isGuestAccount()) {
        // A guest's refresh token is good for 30 days; after that the device
        // key brings the guest back.
        final renewed = await _renewGuest(generation);
        if (renewed != null) return renewed.accessToken;
      }
      if (e.statusCode == 401) {
        // Asking again can never succeed. Remove the dead tokens so later
        // calls and launches see "no session" without another round trip.
        _logger.warning(
          'The backend rejected the refresh token — clearing the session '
          'and requiring sign-in',
        );
        try {
          await _tokens.clear();
        } catch (clearError) {
          _logger.warning('Failed to clear rejected tokens: $clearError');
        }
        throw AuthException(
          'Refresh token rejected: ${e.detail ?? ''}',
          code: refreshRejectedCode,
        );
      }
      if (e.statusCode >= 400 && e.statusCode < 500) {
        throw AuthException(
          'Refresh refused (HTTP ${e.statusCode})',
          code: refreshRefusedCode,
        );
      }
      rethrow; // 5xx: the backend is unwell, the session is not.
    }
    // The person signed out or in again while this was on the wire.
    if (generation != _sessionGeneration) {
      throw AuthException('Session changed during refresh');
    }
    await _tokens.write(tokens.withAccessToken(accessToken));
    return accessToken;
  }

  /// Whether a session is stored.
  ///
  /// A `false` result is INDETERMINATE, not proof the session is gone: a
  /// keystore read that failed also collapses to `false`. Never use `false`
  /// here as grounds for logging the user out — terminal decisions need the
  /// typed errors from an actual refresh (see [isSessionPermanentlyLost]).
  Future<bool> hasValidCredentials() async {
    try {
      return await _tokens.read().timeout(const Duration(seconds: 10)) != null;
    } on TimeoutException {
      // Indeterminate: let getCredentials() make the terminal call.
      _logger.warning('Session check timed out — assuming a session');
      return true;
    } catch (e) {
      _logger.warning('Error checking the stored session: $e');
      return false;
    }
  }

  /// Signs out on this device: the tokens and every local identity marker.
  /// The backend has no session to end; its tokens simply stop being used.
  Future<void> localLogout() async {
    _sessionGeneration++;
    // Disowns an exchange still on the wire: its answer signs no one in.
    _loginAttempt++;
    _forgetPhoneCodes();
    try {
      await _tokens.clear();
    } catch (e) {
      _logger.error('Failed to clear session tokens', e);
    }
    // Only where a sign-in ran: building it here would start the Google SDK
    // on a phone that never used it.
    unawaited(_signIn?.signOutProviders());
    await _clearLocalIdentity();
    _logger.info('Local logout successful');
  }

  /// Clears every local identity marker so a later login can't read stale
  /// identity.
  Future<void> _clearLocalIdentity() async {
    await clearGuestMode();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(StorageKeys.currentUserId);
      await prefs.remove(StorageKeys.userData);
      await prefs.remove(StorageKeys.signInMethod);
    } catch (e) {
      _logger.warning('Failed to clear local identity markers: $e');
    }
  }

  // ========== JWT helpers ==========

  /// Decode a JWT and report whether it is expired (or within [bufferSeconds]
  /// of expiry). Returns true on any parse failure (treat as expired).
  bool isJwtExpired(String jwt, {int bufferSeconds = _kMinTokenTtlSeconds}) {
    try {
      final parts = jwt.split('.');
      if (parts.length != 3) return true;

      final payload = utf8.decode(
        base64Url.decode(base64Url.normalize(parts[1])),
      );
      final claims = jsonDecode(payload) as Map<String, dynamic>;
      final exp = (claims['exp'] as num?)?.toInt();
      if (exp == null) return true;
      final expiryDate = DateTime.fromMillisecondsSinceEpoch(exp * 1000);

      return DateTime.now().isAfter(
        expiryDate.subtract(Duration(seconds: bufferSeconds)),
      );
    } catch (e) {
      _logger.warning('Failed to parse jwt exp: $e');
      return true;
    }
  }

  /// The `sub` claim of [jwt] (the backend user id), or null when it cannot
  /// be read. Unverified: only compared, never trusted.
  String? _jwtSubject(String jwt) {
    try {
      final parts = jwt.split('.');
      if (parts.length != 3) return null;
      final payload = utf8.decode(
        base64Url.decode(base64Url.normalize(parts[1])),
      );
      final sub = (jsonDecode(payload) as Map<String, dynamic>)['sub'];
      return sub is String && sub.isNotEmpty ? sub : null;
    } catch (_) {
      return null;
    }
  }

  /// Seconds of remaining lifetime for [jwt]; 0 if expired/unparseable.
  int jwtRemainingTtlSeconds(String jwt) {
    try {
      final parts = jwt.split('.');
      if (parts.length != 3) return 0;

      final payload = utf8.decode(
        base64Url.decode(base64Url.normalize(parts[1])),
      );
      final claims = jsonDecode(payload) as Map<String, dynamic>;
      final exp = (claims['exp'] as num?)?.toInt();
      if (exp == null) return 0;
      final secs = exp - (DateTime.now().millisecondsSinceEpoch ~/ 1000);
      return secs > 0 ? secs : 0;
    } catch (_) {
      return 0;
    }
  }

  // ========== Failure classification ==========

  /// Whether [error] from a session call means the session is truly gone and
  /// the user must sign in again — as opposed to a transient/offline failure
  /// we should tolerate (keep the user signed in and renew later).
  ///
  /// Permanent: nothing stored, or a refresh token the backend answered 401
  /// to. Offline, timeouts and 5xx stay transient: at app open they are
  /// usually a connectivity problem, and wiping a valid session for that
  /// would be a bug.
  static bool isSessionPermanentlyLost(Object error) =>
      error is AuthException &&
      (error.code == noSessionCode || error.code == refreshRejectedCode);

  /// Whether [error] is a refresh the backend *refused* (any 4xx).
  ///
  /// Deliberately wider than [isSessionPermanentlyLost]: in the reactive 401
  /// path the server just answered us, so we are provably online and talking
  /// to the right backend — a refusal there means the refresh token cannot
  /// be used, and the session must end instead of looping 401s forever.
  static bool isTokenRenewalFailed(Object error) =>
      error is AuthException &&
      (error.code == refreshRejectedCode || error.code == refreshRefusedCode);

  // ========== Guest mode ==========

  /// Save guest mode preference to SharedPreferences
  Future<void> saveGuestMode() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_guestModeKey, true);
      _logger.info('Guest mode saved to preferences');
    } catch (e) {
      _logger.warning('Failed to save guest mode: $e');
    }
  }

  /// Check if user previously chose guest mode
  Future<bool> isGuestMode() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final isGuest = prefs.getBool(_guestModeKey) ?? false;
      return isGuest;
    } catch (e) {
      _logger.warning('Failed to check guest mode: $e');
      return false;
    }
  }

  /// Clear guest mode state (called when user logs in or logs out)
  Future<void> clearGuestMode() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_guestModeKey);
      await prefs.remove(_guestAccountKey);
      _logger.info('Guest mode cleared from preferences');
    } catch (e) {
      _logger.warning('Failed to clear guest mode: $e');
    }
  }

  /// Whether the guest has an account on the backend, whose tokens are the
  /// stored session. False for a guest from before guest accounts, who has
  /// only [isGuestMode].
  Future<bool> isGuestAccount() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getBool(_guestAccountKey) ?? false;
    } catch (e) {
      _logger.warning('Failed to check the guest account: $e');
      return false;
    }
  }

  /// Signs this device's guest in, making the guest first when the device
  /// has none: [name] is needed then, or the call fails with
  /// [guestNameRequiredCode]. The guest's tokens become the session.
  Future<GuestSession> loginAsGuest({String? name}) async {
    const method = 'guest';
    try {
      await initialize();
      final attempt = ++_loginAttempt;
      final guest = await _requestGuest(name: name);
      _throwIfLeft(attempt);
      _sessionGeneration++;
      // Marked first: guest tokens found without the flag would pass for a
      // full account at the next launch. The flag without tokens is nothing.
      await _markGuestAccount();
      await _tokens.write(guest.tokens);
      _logger.info(
        guest.isNew ? 'Guest made; session stored' : 'Guest signed in again',
      );
      return guest;
    } catch (e) {
      throw _loginFailure(method, e);
    }
  }

  /// New tokens for the signed-in guest from its device key, as the backend
  /// asks apps to do at each launch. Null when the backend no longer knows
  /// the guest (it signed in elsewhere, or the key is gone); throws on a
  /// network failure or any other refusal (5xx, 429), which leaves the
  /// stored session as it is.
  Future<SessionTokens?> renewGuestSession() => _renewGuest(_sessionGeneration);

  Future<SessionTokens?> _renewGuest(int generation) async {
    final GuestSession guest;
    try {
      guest = await _requestGuest();
    } on AuthApiException catch (e) {
      // Without a name the backend only makes a guest, so asking for one
      // means it has none for this key. Anything else may pass.
      if (e.statusCode != 400 || e.detail != AuthTokenApi.guestNameRequired) {
        rethrow;
      }
      _logger.warning('The backend no longer knows the guest: $e');
      return null;
    }
    if (generation != _sessionGeneration) {
      throw AuthException('Session changed during refresh');
    }
    await _tokens.write(guest.tokens);
    return guest.tokens;
  }

  /// `POST /auth/guest` with this device's key. A key the backend refuses
  /// as malformed (422) is replaced once.
  Future<GuestSession> _requestGuest({String? name}) async {
    final key = await _deviceKeys.readOrCreate();
    GuestSession guest;
    try {
      guest = await _tokenApi.loginGuest(deviceKey: key, name: name);
    } on AuthApiException catch (e) {
      if (e.statusCode != 422) rethrow;
      _logger.warning('The backend refused the device key; making a new one');
      final replaced = await _deviceKeys.replace();
      guest = await _tokenApi.loginGuest(deviceKey: replaced, name: name);
    }
    // Made without a name, the guest has one the backend picked.
    if (guest.isNew) {
      await setGuestNamePending(name == null);
    } else {
      await _restoreGuestNamePending();
    }
    return guest;
  }

  /// The marker in the preferences is gone after a reinstall on iOS, where
  /// the guest is not; the one beside the device key brings it back.
  Future<void> _restoreGuestNamePending() async {
    try {
      if (!await _deviceKeys.isNamePending()) return;
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(StorageKeys.guestNamePending, true);
    } catch (e) {
      _logger.warning('Could not tell whether the guest has a name: $e');
    }
  }

  /// See [StorageKeys.guestNamePending].
  Future<void> setGuestNamePending(bool pending) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (pending) {
        await prefs.setBool(StorageKeys.guestNamePending, true);
      } else {
        await prefs.remove(StorageKeys.guestNamePending);
      }
    } catch (e) {
      _logger.warning('Failed to note whether the guest has a name: $e');
    }
    try {
      await _deviceKeys.setNamePending(pending);
    } catch (e) {
      _logger.warning('Failed to keep whether the guest has a name: $e');
    }
  }

  /// Marks the stored session as a guest's when it is one. On iOS the tokens
  /// and the device key outlive the app, the flag that says whose they are
  /// does not, and without it a guest who installs the app again would pass
  /// for a full account. Best effort: offline, it is left as it is.
  Future<void> recogniseGuestAfterReinstall() async {
    try {
      if (await isGuestAccount() || !await _deviceKeys.exists()) return;
      final stored = await _tokens.read();
      if (stored == null) return;
      final generation = _sessionGeneration;
      final guest = await _requestGuest().timeout(_kRefreshTimeout);
      if (generation != _sessionGeneration ||
          _jwtSubject(guest.tokens.accessToken) !=
              _jwtSubject(stored.accessToken)) {
        return;
      }
      await _markGuestAccount();
      _logger.info('The session kept from an earlier install is a guest\'s');
    } catch (e) {
      _logger.warning('Could not tell whose the kept session is: $e');
    }
  }

  Future<void> _markGuestAccount() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_guestModeKey, true);
    await prefs.setBool(_guestAccountKey, true);
  }

  /// Ends the guest's backend session but keeps guest mode: the guest goes
  /// on as a guest without an account, and can get one again from the
  /// device key or with a name.
  ///
  /// It leaves a sign-in under way alone: the guest's session can end while
  /// what they did is being sent before the exchange, and the sign-in still
  /// goes ahead (the backend ignores the dead guest token). Once that sign-in
  /// has stored its session the guest is gone, so nothing is cleared.
  Future<void> endGuestAccount() async {
    if (!await isGuestAccount()) return;
    _sessionGeneration++;
    try {
      await _tokens.clear();
    } catch (e) {
      _logger.warning('Failed to clear the guest session: $e');
    }
    await _clearGuestAccountFlag();
  }

  Future<void> _clearGuestAccountFlag() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_guestAccountKey);
    } catch (e) {
      _logger.warning('Failed to clear the guest account flag: $e');
    }
  }

  /// Continue as guest mode
  Future<void> continueAsGuest() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_guestModeKey, true);
      _logger.info('Guest mode saved to preferences');
    } catch (e) {
      _logger.warning('Failed to save guest mode: $e');
    }
  }
}

/// How a phone sign-in continues after the number was submitted.
class PhoneLoginStart {
  const PhoneLoginStart.codeSent({
    required String this.verificationId,
    this.resendToken,
    this.autoSignIn,
  }) : session = null;

  const PhoneLoginStart.signedIn(SessionTokens this.session)
    : verificationId = null,
      resendToken = null,
      autoSignIn = null;

  /// Set when an SMS code went out.
  final String? verificationId;
  final int? resendToken;

  /// Set when the number was verified without a code (Android).
  final SessionTokens? session;

  /// After a code went out: completes with the session if Android reads the
  /// SMS and signs in by itself, with null if it does not.
  final Future<SessionTokens?>? autoSignIn;
}

class AuthException implements Exception {
  final String message;
  final String? code;

  /// For [AuthService.tooManyGuestSignupsCode]: how long to wait.
  final Duration? retryAfter;

  AuthException(this.message, {this.code, this.retryAfter});

  @override
  String toString() => 'AuthException: $message';
}
