import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_pecha/core/storage/storage_keys.dart';
import 'package:flutter_pecha/features/auth/auth_service.dart';
import 'package:flutter_pecha/features/auth/data/session/auth_token_api.dart';
import 'package:flutter_pecha/features/auth/data/session/firebase_sign_in.dart';
import 'package:flutter_pecha/features/auth/data/session/guest_device_key_store.dart';
import 'package:flutter_pecha/features/auth/data/session/legacy_auth0_cleanup.dart';
import 'package:flutter_pecha/features/auth/data/session/session_token_store.dart';
import 'package:flutter_pecha/features/auth/domain/entities/account_names.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// An unsigned JWT that expires [expiresIn] from now.
String _jwt({
  Duration expiresIn = const Duration(hours: 1),
  String tag = '',
  String sub = 'u-1',
}) {
  String seg(Map<String, dynamic> m) =>
      base64Url.encode(utf8.encode(jsonEncode(m))).replaceAll('=', '');
  final exp =
      DateTime.now().add(expiresIn).millisecondsSinceEpoch ~/ 1000;
  return '${seg({'alg': 'HS256'})}.${seg({'sub': sub, 'exp': exp, 'tag': tag})}.sig';
}

class _Store implements SessionTokenStore {
  SessionTokens? tokens;
  Object? readError;
  int clears = 0;

  @override
  Future<SessionTokens?> read() async {
    if (readError != null) throw readError!;
    return tokens;
  }

  @override
  Future<void> write(SessionTokens tokens) async => this.tokens = tokens;

  @override
  Future<void> clear() async {
    clears++;
    tokens = null;
  }
}

class _Api implements AuthTokenApi {
  /// Each exchange takes the next: tokens to return, an error to throw, or a
  /// `Completer<SessionTokens>` to hold the call open.
  final List<Object> exchangeResults = [];
  final List<({String token, String? first, String? last})> exchanges = [];

  /// Each refresh takes the next: an access token, an error, or a
  /// `Completer<String>` to hold the call open.
  final List<Object> refreshResults = [];
  final List<String> refreshes = [];

  /// The guest token sent with each exchange.
  final List<String?> exchangeGuestTokens = [];

  /// Each guest call takes the next: a [GuestSession] or an error.
  final List<Object> guestResults = [];
  final List<({String key, String? name})> guestCalls = [];

  @override
  Future<SessionTokens> exchangeFirebaseToken({
    required String firebaseToken,
    String? firstName,
    String? lastName,
    String? guestToken,
  }) async {
    exchanges.add((token: firebaseToken, first: firstName, last: lastName));
    exchangeGuestTokens.add(guestToken);
    final result = exchangeResults.removeAt(0);
    if (result is SessionTokens) return result;
    if (result is Completer<SessionTokens>) return result.future;
    throw result;
  }

  /// Each email call (sign-in, sign-up, reset) takes the next: tokens to
  /// return, null for a reset that went through, or an error to throw.
  final List<Object?> emailResults = [];
  final List<({String path, String email, String? password})> emailCalls =
      [];
  final List<({String first, String last})> registeredNames = [];

  Future<T> _email<T>(String path, String email, String? password) async {
    emailCalls.add((path: path, email: email, password: password));
    final result = emailResults.removeAt(0);
    if (result is T) return result;
    throw result!;
  }

  @override
  Future<SessionTokens> loginWithPassword({
    required String email,
    required String password,
  }) => _email(AuthTokenApi.passwordLoginPath, email, password);

  @override
  Future<SessionTokens> registerWithPassword({
    required String firstName,
    required String lastName,
    required String email,
    required String password,
  }) {
    registeredNames.add((first: firstName, last: lastName));
    return _email(AuthTokenApi.registerPath, email, password);
  }

  @override
  Future<void> requestPasswordReset(String email) async {
    // Everything is a `void`, so the error is told apart by hand.
    final result = await _email<Object?>(
      AuthTokenApi.passwordResetPath,
      email,
      null,
    );
    if (result != null) throw result;
  }

  @override
  Future<GuestSession> loginGuest({
    required String deviceKey,
    String? name,
  }) async {
    guestCalls.add((key: deviceKey, name: name));
    final result = guestResults.removeAt(0);
    if (result is GuestSession) return result;
    throw result;
  }

  @override
  Future<String> refreshAccessToken(String refreshToken) async {
    refreshes.add(refreshToken);
    final result = refreshResults.removeAt(0);
    if (result is String) return result;
    if (result is Completer<String>) return result.future;
    throw result;
  }
}

class _SignIn implements FirebaseSignIn {
  Object google = const FirebaseProof(
    idToken: 'firebase-google',
    firstName: 'Tenzin',
    lastName: 'Dolma',
  );
  Object apple = const FirebaseProof(idToken: 'firebase-apple');
  Object phoneStart = const PhoneVerificationCodeSent(
    verificationId: 'v-1',
    resendToken: 7,
  );
  Object smsCode = const FirebaseProof(idToken: 'firebase-phone');
  int smsCodeSignIns = 0;

  final List<String> verified = [];
  int? lastResendToken;
  int providerSignOuts = 0;

  Future<T> _answer<T>(Object value) async {
    if (value is T) return value as T;
    throw value;
  }

  @override
  Future<FirebaseProof> signInWithGoogle() => _answer(google);

  @override
  Future<FirebaseProof> signInWithApple() => _answer(apple);

  @override
  Future<PhoneVerificationStart> verifyPhoneNumber(
    String phoneNumber, {
    int? resendToken,
  }) {
    verified.add(phoneNumber);
    lastResendToken = resendToken;
    return _answer(phoneStart);
  }

  @override
  Future<FirebaseProof> signInWithSmsCode({
    required String verificationId,
    required String smsCode,
  }) {
    smsCodeSignIns++;
    return _answer(this.smsCode);
  }

  @override
  Future<void> signOutProviders() async => providerSignOuts++;
}

class _Cleanup implements LegacyAuth0Cleanup {
  _Cleanup(this.removed);

  final bool removed;
  int runs = 0;

  @override
  Future<bool> run() async {
    runs++;
    return removed;
  }
}

class _Keys implements GuestDeviceKeyStore {
  String key = 'k' * 40;
  int replaced = 0;
  int clears = 0;
  Object? clearError;
  bool stored = false;

  @override
  Future<bool> exists() async => stored;

  @override
  Future<String> readOrCreate() async => key;

  @override
  Future<String> replace() async {
    replaced++;
    return key = 'r' * 40;
  }

  bool namePending = false;

  @override
  Future<bool> isNamePending() async => namePending;

  @override
  Future<void> setNamePending(bool pending) async => namePending = pending;

  @override
  Future<void> clear() async {
    clears++;
    if (clearError != null) throw clearError!;
  }
}

Matcher _authException(String code) =>
    isA<AuthException>().having((e) => e.code, 'code', code);

void main() {
  late _Store store;
  late _Api api;
  late _SignIn signIn;
  late _Keys keys;
  late AuthService auth;

  AuthService build({bool legacyRemoved = false}) => AuthService.forTesting(
    store: store,
    api: api,
    signIn: signIn,
    legacyCleanup: _Cleanup(legacyRemoved),
    guestKeys: keys,
  );

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    store = _Store();
    api = _Api();
    signIn = _SignIn();
    keys = _Keys();
    auth = build();
  });

  final session = SessionTokens(
    accessToken: _jwt(tag: 'first'),
    refreshToken: 'refresh-1',
  );

  group('sign-in', () {
    test('Google: exchanges the Firebase token and stores the session',
        () async {
      api.exchangeResults.add(session);

      final tokens = await auth.loginWithGoogle();

      expect(tokens.accessToken, session.accessToken);
      expect(store.tokens?.refreshToken, 'refresh-1');
      expect(api.exchanges.single, (
        token: 'firebase-google',
        first: 'Tenzin',
        last: 'Dolma',
      ));
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString(StorageKeys.signInMethod), 'google');
    });

    test('Apple and phone record their own sign-in method', () async {
      api.exchangeResults.addAll([session, session]);
      final prefs = await SharedPreferences.getInstance();

      await auth.loginWithApple();
      expect(prefs.getString(StorageKeys.signInMethod), 'apple');

      await auth.loginWithPhoneCode(verificationId: 'v-1', smsCode: '123456');
      expect(prefs.getString(StorageKeys.signInMethod), 'phone');
      expect(api.exchanges.last.token, 'firebase-phone');
    });

    test('a cancelled sign-in stores nothing', () async {
      signIn.google = const FirebaseSignInException(
        FirebaseSignInException.cancelled,
      );

      await expectLater(
        auth.loginWithGoogle(),
        throwsA(_authException(AuthService.cancelledCode)),
      );
      expect(store.tokens, isNull);
      expect(api.exchanges, isEmpty);
    });

    test('a Firebase error keeps its code for the screen to word', () async {
      signIn.smsCode = const FirebaseSignInException(
        'invalid-verification-code',
      );

      await expectLater(
        auth.loginWithPhoneCode(verificationId: 'v-1', smsCode: '000000'),
        throwsA(_authException('invalid-verification-code')),
      );
    });

    test("the provider's own words are kept for the logs", () async {
      signIn.google = const FirebaseSignInException(
        'google-unknownError',
        '[16] Account reauth failed.',
      );

      await expectLater(
        auth.loginWithGoogle(),
        throwsA(
          isA<AuthException>()
              .having((e) => e.code, 'code', 'google-unknownError')
              .having(
                (e) => e.message,
                'message',
                contains('[16] Account reauth failed.'),
              ),
        ),
      );
    });

    test('a refused exchange reports its status, and offline is "network"',
        () async {
      api.exchangeResults.add(const AuthApiException(403, 'not verified'));
      await expectLater(
        auth.loginWithGoogle(),
        throwsA(_authException('http_403')),
      );

      api.exchangeResults.add(
        DioException(
          requestOptions: RequestOptions(path: '/x'),
          type: DioExceptionType.connectionError,
        ),
      );
      await expectLater(
        auth.loginWithGoogle(),
        throwsA(_authException('network')),
      );
      expect(store.tokens, isNull);
    });
  });

  group('a new account the provider shared no full name for', () {
    test('phone: created with the placeholder, without asking', () async {
      // The first exchange carries no name and is refused; the second is the
      // same Firebase token with the placeholder.
      api.exchangeResults.addAll([
        const ProfileNamesRequiredException(),
        session,
      ]);

      await auth.loginWithPhoneCode(verificationId: 'v-1', smsCode: '123456');

      expect(api.exchanges, [
        (token: 'firebase-phone', first: null, last: null),
        (
          token: 'firebase-phone',
          first: AccountNames.placeholder.first,
          last: AccountNames.placeholder.last,
        ),
      ]);
      expect(store.tokens?.accessToken, session.accessToken);
      final prefs = await SharedPreferences.getInstance();
      // What makes onboarding ask a phone account what to call it.
      expect(prefs.getString(StorageKeys.signInMethod), 'phone');
    });

    test('Google with a single name: that name stands for both', () async {
      signIn.google = const FirebaseProof(
        idToken: 'firebase-google',
        firstName: 'Tenzin',
      );
      api.exchangeResults.addAll([
        const ProfileNamesRequiredException(),
        session,
      ]);

      await auth.loginWithGoogle();

      expect(api.exchanges.last, (
        token: 'firebase-google',
        first: 'Tenzin',
        last: 'Tenzin',
      ));
      expect(store.tokens, isNotNull);
    });

    test('Apple withholding the name: the placeholder', () async {
      api.exchangeResults.addAll([
        const ProfileNamesRequiredException(),
        session,
      ]);

      await auth.loginWithApple();

      expect(api.exchanges.last.first, AccountNames.placeholder.first);
      expect(api.exchanges.last.last, AccountNames.placeholder.last);
    });

    test('an existing account is never sent a made-up name', () async {
      // Apple shares no name on a later sign-in. The account exists, so the
      // first exchange succeeds and nothing is filled in.
      api.exchangeResults.add(session);

      await auth.loginWithApple();

      expect(api.exchanges.single, (
        token: 'firebase-apple',
        first: null,
        last: null,
      ));
    });

    test('still refused with names filled in: a failure, not a loop', () async {
      api.exchangeResults.addAll([
        const ProfileNamesRequiredException(),
        const ProfileNamesRequiredException(),
      ]);

      await expectLater(
        auth.loginWithApple(),
        throwsA(_authException('http_422')),
      );
      expect(api.exchanges, hasLength(2));
      expect(store.tokens, isNull);
    });
  });

  group('a sign-in the person left', () {
    final other = SessionTokens(
      accessToken: _jwt(tag: 'other'),
      refreshToken: 'refresh-other',
    );

    test('an exchange that answers late does not replace a newer sign-in',
        () async {
      final pending = Completer<SessionTokens>();
      api.exchangeResults.add(pending);
      final first = auth.loginWithApple();
      await Future<void>.delayed(Duration.zero);

      // The person gives up on Apple and signs in with Google instead.
      api.exchangeResults.add(other);
      await auth.loginWithGoogle();
      pending.complete(session);

      await expectLater(
        first,
        throwsA(_authException(AuthService.cancelledCode)),
      );
      expect(store.tokens?.refreshToken, 'refresh-other');
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString(StorageKeys.signInMethod), 'google');
    });

    test('nor is its retry with filled-in names sent', () async {
      final pending = Completer<SessionTokens>();
      api.exchangeResults.add(pending);
      final first = auth.loginWithApple();
      await Future<void>.delayed(Duration.zero);

      api.exchangeResults.add(other);
      await auth.loginWithGoogle();
      pending.completeError(const ProfileNamesRequiredException());

      await expectLater(
        first,
        throwsA(_authException(AuthService.cancelledCode)),
      );
      // Apple's first try and Google's: no third call for the abandoned one.
      expect(api.exchanges, hasLength(2));
    });

    test('signing out drops an exchange still on the wire', () async {
      final pending = Completer<SessionTokens>();
      api.exchangeResults.add(pending);
      final login = auth.loginWithGoogle();
      await Future<void>.delayed(Duration.zero);

      await auth.localLogout();
      pending.complete(session);

      await expectLater(login, throwsA(isA<AuthException>()));
      expect(store.tokens, isNull);
    });
  });

  group('phone', () {
    test('a sent code returns what the code step needs', () async {
      final start = await auth.requestPhoneCode('+919876543210');

      expect(start.verificationId, 'v-1');
      expect(start.resendToken, 7);
      expect(start.session, isNull);
      expect(signIn.verified, ['+919876543210']);
      expect(store.tokens, isNull);
    });

    test('a resend passes the token from the first request', () async {
      await auth.requestPhoneCode('+919876543210', resendToken: 7);
      expect(signIn.lastResendToken, 7);
    });

    test('a number Android verified without a code signs in at once',
        () async {
      signIn.phoneStart = const PhoneVerificationAutoVerified(
        FirebaseProof(idToken: 'firebase-auto'),
      );
      api.exchangeResults.add(session);

      final start = await auth.requestPhoneCode('+919876543210');

      expect(start.session?.accessToken, session.accessToken);
      expect(start.verificationId, isNull);
      expect(store.tokens, isNotNull);
    });

    test('Android reading the SMS signs in without a typed code', () async {
      final sms = Completer<FirebaseProof?>();
      signIn.phoneStart = PhoneVerificationCodeSent(
        verificationId: 'v-1',
        autoVerified: sms.future,
      );
      api.exchangeResults.add(session);

      final start = await auth.requestPhoneCode('+919876543210');
      expect(store.tokens, isNull);

      sms.complete(const FirebaseProof(idToken: 'firebase-auto'));
      final tokens = await start.autoSignIn;

      expect(tokens?.accessToken, session.accessToken);
      expect(store.tokens, isNotNull);
      expect(api.exchanges.single.token, 'firebase-auto');
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString(StorageKeys.signInMethod), 'phone');
    });

    test('a code typed first wins: the late automatic sign-in is dropped',
        () async {
      final sms = Completer<FirebaseProof?>();
      signIn.phoneStart = PhoneVerificationCodeSent(
        verificationId: 'v-1',
        autoVerified: sms.future,
      );
      final start = await auth.requestPhoneCode('+919876543210');

      api.exchangeResults.add(session);
      await auth.loginWithPhoneCode(verificationId: 'v-1', smsCode: '123456');
      sms.complete(const FirebaseProof(idToken: 'firebase-auto'));

      expect(await start.autoSignIn, isNull);
      // Only the typed code's exchange was ever stored.
      expect(store.tokens?.accessToken, session.accessToken);
    });

    test('a code typed while Android is signing in with it joins that '
        'sign-in: one exchange, handed to the code screen', () async {
      final sms = Completer<FirebaseProof?>();
      signIn.phoneStart = PhoneVerificationCodeSent(
        verificationId: 'v-1',
        autoVerified: sms.future,
      );
      final start = await auth.requestPhoneCode('+919876543210');

      // Android read the SMS; its exchange is on the wire.
      final held = Completer<SessionTokens>();
      api.exchangeResults.add(held);
      sms.complete(const FirebaseProof(idToken: 'firebase-auto'));
      await pumpEventQueue();
      // The keyboard filled the same code in.
      final typed = auth.loginWithPhoneCode(
        verificationId: 'v-1',
        smsCode: '123456',
      );
      held.complete(session);

      expect((await typed).accessToken, session.accessToken);
      expect(await start.autoSignIn, isNull);
      expect(api.exchanges.single.token, 'firebase-auto');
      expect(signIn.smsCodeSignIns, 0);
      expect(store.tokens?.accessToken, session.accessToken);
    });

    test('a mistyped code is forgotten, so the right one is tried', () async {
      await auth.requestPhoneCode('+919876543210');
      signIn.smsCode = const FirebaseSignInException(
        'invalid-verification-code',
      );
      await expectLater(
        auth.loginWithPhoneCode(verificationId: 'v-1', smsCode: '000000'),
        throwsA(_authException('invalid-verification-code')),
      );

      signIn.smsCode = const FirebaseProof(idToken: 'firebase-phone');
      api.exchangeResults.add(session);
      final tokens = await auth.loginWithPhoneCode(
        verificationId: 'v-1',
        smsCode: '123456',
      );

      expect(tokens.accessToken, session.accessToken);
      expect(signIn.smsCodeSignIns, 2);
    });

    test('leaving the code screen drops a late automatic sign-in', () async {
      final sms = Completer<FirebaseProof?>();
      signIn.phoneStart = PhoneVerificationCodeSent(
        verificationId: 'v-1',
        autoVerified: sms.future,
      );
      final start = await auth.requestPhoneCode('+919876543210');

      // Left the screen, or went back to change the number.
      auth.cancelPhoneSignIn();
      api.exchangeResults.add(session);
      sms.complete(const FirebaseProof(idToken: 'firebase-auto'));

      expect(await start.autoSignIn, isNull);
      expect(store.tokens, isNull);
    });

    test('no SMS read (iOS, or the wait ran out): nothing happens', () async {
      signIn.phoneStart = PhoneVerificationCodeSent(
        verificationId: 'v-1',
        autoVerified: Future.value(),
      );

      final start = await auth.requestPhoneCode('+919876543210');

      expect(await start.autoSignIn, isNull);
      expect(api.exchanges, isEmpty);
    });

    test('an automatic sign-in the backend refuses leaves the code screen',
        () async {
      signIn.phoneStart = PhoneVerificationCodeSent(
        verificationId: 'v-1',
        autoVerified: Future.value(
          const FirebaseProof(idToken: 'firebase-auto'),
        ),
      );
      api.exchangeResults.add(const AuthApiException(503, null));

      final start = await auth.requestPhoneCode('+919876543210');

      expect(await start.autoSignIn, isNull);
      expect(store.tokens, isNull);
    });

    test('a number Firebase refuses reports why', () async {
      signIn.phoneStart = const FirebaseSignInException('invalid-phone-number');
      await expectLater(
        auth.requestPhoneCode('+1'),
        throwsA(_authException('invalid-phone-number')),
      );
    });
  });

  group('the API bearer', () {
    test('is the stored access token while it is fresh', () async {
      store.tokens = session;

      expect(await auth.getValidAccessToken(), session.accessToken);
      expect(api.refreshes, isEmpty);
    });

    test('is renewed ahead of the request when about to expire', () async {
      store.tokens = SessionTokens(
        accessToken: _jwt(expiresIn: const Duration(seconds: 30)),
        refreshToken: 'refresh-1',
      );
      final renewed = _jwt(tag: 'renewed');
      api.refreshResults.add(renewed);

      expect(await auth.getValidAccessToken(), renewed);
      expect(api.refreshes, ['refresh-1']);
      expect(store.tokens?.accessToken, renewed);
      // The backend does not renew the refresh token.
      expect(store.tokens?.refreshToken, 'refresh-1');
    });

    test('a forced refresh asks even while the token looks fresh', () async {
      store.tokens = session;
      final renewed = _jwt(tag: 'renewed');
      api.refreshResults.add(renewed);

      expect(await auth.forceRefreshAccessToken(), renewed);
      expect(api.refreshes, hasLength(1));
    });

    test('concurrent callers share one refresh', () async {
      store.tokens = session;
      final pending = Completer<String>();
      api.refreshResults.add(pending);

      final calls = [
        auth.forceRefreshAccessToken(),
        auth.forceRefreshAccessToken(),
        auth.forceRefreshAccessToken(),
      ];
      await Future<void>.delayed(Duration.zero);
      pending.complete(_jwt(tag: 'renewed'));
      final results = await Future.wait(calls);

      expect(api.refreshes, hasLength(1));
      expect(results.toSet(), hasLength(1));
    });

    test('with nothing stored there is no session', () async {
      await expectLater(
        auth.getValidAccessToken(),
        throwsA(_authException(AuthService.noSessionCode)),
      );
      await expectLater(
        auth.forceRefreshAccessToken(),
        throwsA(_authException(AuthService.noSessionCode)),
      );
      expect(api.refreshes, isEmpty);
    });
  });

  group('a refresh that fails', () {
    setUp(() => store.tokens = session);

    test('401 ends the session: tokens cleared, never asked again', () async {
      api.refreshResults.add(const AuthApiException(401, 'Refresh token expired'));

      Object? error;
      try {
        await auth.forceRefreshAccessToken();
      } catch (e) {
        error = e;
      }

      expect(error, _authException(AuthService.refreshRejectedCode));
      expect(AuthService.isSessionPermanentlyLost(error!), isTrue);
      expect(store.tokens, isNull);

      // Later requests fail fast instead of sending the dead token again.
      await expectLater(
        auth.getValidAccessToken(),
        throwsA(_authException(AuthService.noSessionCode)),
      );
      expect(api.refreshes, hasLength(1));
    });

    test('another 4xx is a refusal, and keeps the tokens', () async {
      api.refreshResults.add(const AuthApiException(404, 'Not Found'));

      Object? error;
      try {
        await auth.forceRefreshAccessToken();
      } catch (e) {
        error = e;
      }

      expect(error, _authException(AuthService.refreshRefusedCode));
      expect(AuthService.isSessionPermanentlyLost(error!), isFalse);
      expect(AuthService.isTokenRenewalFailed(error), isTrue);
      expect(store.tokens, isNotNull);
    });

    test('a 5xx or no connection keeps the session', () async {
      api.refreshResults.add(const AuthApiException(503, null));
      Object? error;
      try {
        await auth.forceRefreshAccessToken();
      } catch (e) {
        error = e;
      }
      expect(AuthService.isSessionPermanentlyLost(error!), isFalse);
      expect(AuthService.isTokenRenewalFailed(error), isFalse);

      api.refreshResults.add(
        DioException(
          requestOptions: RequestOptions(path: '/x'),
          type: DioExceptionType.connectionError,
        ),
      );
      try {
        await auth.forceRefreshAccessToken();
      } catch (e) {
        error = e;
      }
      expect(AuthService.isSessionPermanentlyLost(error), isFalse);
      expect(AuthService.isTokenRenewalFailed(error), isFalse);
      expect(store.tokens?.accessToken, session.accessToken);
    });

    test('a 401 that lands after a new sign-in leaves the new session alone',
        () async {
      final pending = Completer<String>();
      api.refreshResults.add(pending);
      final refresh = auth.forceRefreshAccessToken();
      await Future<void>.delayed(Duration.zero);

      final next = SessionTokens(
        accessToken: _jwt(tag: 'next'),
        refreshToken: 'refresh-2',
      );
      api.exchangeResults.add(next);
      await auth.loginWithGoogle();

      pending.completeError(const AuthApiException(401, 'expired'));
      final error = await refresh.then<Object?>((_) => null, onError: (e) => e);

      expect(error, isA<AuthException>());
      // Not a terminal code: the 401 path signs out on those, which would
      // end the new session.
      expect(AuthService.isSessionPermanentlyLost(error!), isFalse);
      expect(AuthService.isTokenRenewalFailed(error), isFalse);
      expect(store.tokens?.refreshToken, 'refresh-2');
      expect(store.clears, 0);
    });

    test('a refusal that lands after a new sign-in does not end it', () async {
      final pending = Completer<String>();
      api.refreshResults.add(pending);
      final refresh = auth.forceRefreshAccessToken();
      await Future<void>.delayed(Duration.zero);

      api.exchangeResults.add(
        SessionTokens(accessToken: _jwt(tag: 'next'), refreshToken: 'refresh-2'),
      );
      await auth.loginWithGoogle();

      pending.completeError(const AuthApiException(403, 'refused'));
      final error = await refresh.then<Object?>((_) => null, onError: (e) => e);

      expect(error, isA<AuthException>());
      expect(AuthService.isSessionPermanentlyLost(error!), isFalse);
      expect(AuthService.isTokenRenewalFailed(error), isFalse);
      expect(store.tokens?.refreshToken, 'refresh-2');
    });

    test('a token that arrives after sign-out is not stored', () async {
      final pending = Completer<String>();
      api.refreshResults.add(pending);
      final refresh = auth.forceRefreshAccessToken();
      await Future<void>.delayed(Duration.zero);

      await auth.localLogout();
      pending.complete(_jwt(tag: 'late'));

      await expectLater(refresh, throwsA(isA<AuthException>()));
      expect(store.tokens, isNull);
    });
  });

  group('the stored session', () {
    test('hasValidCredentials follows the store', () async {
      expect(await auth.hasValidCredentials(), isFalse);
      store.tokens = session;
      expect(await auth.hasValidCredentials(), isTrue);
    });

    test('a store that cannot be read is "no" without ending anything',
        () async {
      store.tokens = session;
      store.readError = StateError('keystore locked');

      expect(await auth.hasValidCredentials(), isFalse);
      expect(store.clears, 0);
    });

    test('getCredentials renews an expiring access token first', () async {
      store.tokens = SessionTokens(
        accessToken: _jwt(expiresIn: const Duration(seconds: 10)),
        refreshToken: 'refresh-1',
      );
      final renewed = _jwt(tag: 'renewed');
      api.refreshResults.add(renewed);

      final tokens = await auth.getCredentials();

      expect(tokens.accessToken, renewed);
      expect(tokens.refreshToken, 'refresh-1');
    });

    test('logout clears the tokens and every identity marker', () async {
      SharedPreferences.setMockInitialValues({
        StorageKeys.currentUserId: 'u-1',
        StorageKeys.userData: '{}',
        StorageKeys.signInMethod: 'google',
        'is_guest_mode': true,
      });
      store.tokens = session;

      await auth.localLogout();

      expect(store.tokens, isNull);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString(StorageKeys.currentUserId), isNull);
      expect(prefs.getString(StorageKeys.userData), isNull);
      expect(prefs.getString(StorageKeys.signInMethod), isNull);
      expect(prefs.getBool('is_guest_mode'), isNull);
      expect(signIn.providerSignOuts, 1);
    });

    test('the method last used on this phone survives signing out', () async {
      api.exchangeResults.add(session);
      await auth.loginWithGoogle();

      await auth.localLogout();

      // What marks the "Last used" button the next time.
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString(StorageKeys.lastSignInMethod), 'google');
      expect(prefs.getString(StorageKeys.signInMethod), isNull);
    });
  });

  group('initialize', () {
    test('reports a removed Auth0 session once', () async {
      auth = build(legacyRemoved: true);

      await auth.initialize();
      await auth.initialize();

      expect(auth.takeLegacySessionRemoved(), isTrue);
      expect(auth.takeLegacySessionRemoved(), isFalse);
    });

    test('reports nothing on a phone that had no Auth0 session', () async {
      await auth.initialize();
      expect(auth.takeLegacySessionRemoved(), isFalse);
    });
  });

  group('guest accounts', () {
    final guestTokens = SessionTokens(
      accessToken: _jwt(tag: 'guest'),
      refreshToken: 'guest-refresh',
    );
    GuestSession guest({bool isNew = true}) =>
        GuestSession(userId: 'g-1', isNew: isNew, tokens: guestTokens);

    Future<bool?> prefsFlag(String key) async =>
        (await SharedPreferences.getInstance()).getBool(key);

    test(
      'a guest with a name gets an account whose tokens are the session',
      () async {
        api.guestResults.add(guest());

        final result = await auth.loginAsGuest(name: 'Tashi');

        expect(result.isNew, isTrue);
        expect(api.guestCalls.single, (key: keys.key, name: 'Tashi'));
        expect(store.tokens?.accessToken, guestTokens.accessToken);
        expect(await prefsFlag(StorageKeys.isGuestMode), isTrue);
        expect(await auth.isGuestAccount(), isTrue);
      },
    );

    test('a new guest without a name is asked for one', () async {
      api.guestResults.add(
        const AuthApiException(400, AuthTokenApi.guestNameRequired),
      );

      await expectLater(
        auth.loginAsGuest(),
        throwsA(_authException(AuthService.guestNameRequiredCode)),
      );
      expect(store.tokens, isNull);
      expect(await auth.isGuestAccount(), isFalse);
    });

    test('too many guests from one network says when to try again', () async {
      api.guestResults.add(
        const AuthApiException(
          429,
          AuthTokenApi.tooManyGuestSignups,
          retryAfter: Duration(hours: 1),
        ),
      );

      await expectLater(
        auth.loginAsGuest(name: 'Tashi'),
        throwsA(
          isA<AuthException>()
              .having(
                (e) => e.code,
                'code',
                AuthService.tooManyGuestSignupsCode,
              )
              .having((e) => e.retryAfter, 'retryAfter', Duration(hours: 1)),
        ),
      );
    });

    test('a guest without a name is still asked after a reinstall', () async {
      Future<bool?> pending() async => (await SharedPreferences.getInstance())
          .getBool(StorageKeys.guestNamePending);
      api.guestResults.addAll([guest(), guest(isNew: false)]);
      await auth.loginAsGuest();
      expect(await pending(), isTrue);

      // On iOS the preferences go with the app; the keychain does not.
      keys.stored = true;
      SharedPreferences.setMockInitialValues({});
      auth = build();
      await auth.recogniseGuestAfterReinstall();
      expect(await auth.isGuestAccount(), isTrue);
      expect(await pending(), isTrue);

      // Once they have said it, no reinstall asks again.
      await auth.setGuestNamePending(false);
      SharedPreferences.setMockInitialValues({});
      auth = build();
      api.guestResults.add(guest(isNew: false));
      await auth.recogniseGuestAfterReinstall();
      expect(await auth.isGuestAccount(), isTrue);
      expect(await pending(), isNull);
    });

    test('a device key the backend refuses is replaced once', () async {
      api.guestResults.addAll([const AuthApiException(422, null), guest()]);

      await auth.loginAsGuest(name: 'Tashi');

      expect(keys.replaced, 1);
      expect(api.guestCalls.map((c) => c.key), ['k' * 40, 'r' * 40]);
    });

    test(
      'a refused refresh brings the guest back from the device key',
      () async {
        api.guestResults.addAll([guest(), guest(isNew: false)]);
        await auth.loginAsGuest(name: 'Tashi');
        final renewed = SessionTokens(
          accessToken: _jwt(tag: 'renewed'),
          refreshToken: 'guest-refresh-2',
        );
        api.guestResults
          ..clear()
          ..add(GuestSession(userId: 'g-1', isNew: false, tokens: renewed));
        api.refreshResults.add(const AuthApiException(401, 'expired'));

        final token = await auth.forceRefreshAccessToken();

        expect(token, renewed.accessToken);
        expect(store.tokens?.refreshToken, 'guest-refresh-2');
        expect(api.guestCalls.last, (key: keys.key, name: null));
      },
    );

    test('a guest the backend no longer knows ends like any session', () async {
      api.guestResults.add(guest());
      await auth.loginAsGuest(name: 'Tashi');
      api.guestResults.add(
        const AuthApiException(400, AuthTokenApi.guestNameRequired),
      );
      api.refreshResults.add(const AuthApiException(401, 'expired'));

      await expectLater(
        auth.forceRefreshAccessToken(),
        throwsA(_authException(AuthService.refreshRejectedCode)),
      );
      expect(store.tokens, isNull);
    });

    for (final status in [500, 429]) {
      test('a guest renewal answered $status keeps the session', () async {
        api.guestResults.add(guest());
        await auth.loginAsGuest(name: 'Tashi');
        api.guestResults.add(AuthApiException(status, 'unwell'));

        await expectLater(
          auth.renewGuestSession(),
          throwsA(isA<AuthApiException>()),
        );
        expect(store.tokens?.accessToken, guestTokens.accessToken);
        expect(await auth.isGuestAccount(), isTrue);
      });

      test(
        'a refused refresh whose renewal gets $status keeps the session',
        () async {
          api.guestResults.add(guest());
          await auth.loginAsGuest(name: 'Tashi');
          api.guestResults.add(AuthApiException(status, 'unwell'));
          api.refreshResults.add(const AuthApiException(401, 'expired'));

          await expectLater(
            auth.forceRefreshAccessToken(),
            throwsA(isNot(_authException(AuthService.refreshRejectedCode))),
          );
          expect(store.tokens, isNotNull);
        },
      );
    }

    test(
      'a guest renewal is lost only when the backend asks for a name',
      () async {
        api.guestResults.add(guest());
        await auth.loginAsGuest(name: 'Tashi');
        api.guestResults.add(
          const AuthApiException(400, AuthTokenApi.guestNameRequired),
        );

        expect(await auth.renewGuestSession(), isNull);
      },
    );

    test('signing in sends the guest token, and the guest flags go', () async {
      api.guestResults.add(guest());
      await auth.loginAsGuest(name: 'Tashi');
      api.exchangeResults.add(session);

      await auth.loginWithGoogle();

      expect(api.exchangeGuestTokens.single, guestTokens.accessToken);
      expect(store.tokens?.accessToken, session.accessToken);
      // AuthNotifier clears guest mode once signed in.
      await auth.clearGuestMode();
      expect(await auth.isGuestAccount(), isFalse);
      expect(await prefsFlag(StorageKeys.isGuestMode), isNull);
    });

    test('a sign-in without a guest sends no guest token', () async {
      api.exchangeResults.add(session);

      await auth.loginWithGoogle();

      expect(api.exchangeGuestTokens.single, isNull);
    });

    test('a guest who signs in forgets the device key', () async {
      api.guestResults.add(guest());
      await auth.loginAsGuest(name: 'Tashi');
      api.exchangeResults.add(session);

      await auth.loginWithPhoneCode(verificationId: 'v-1', smsCode: '123456');

      expect(api.exchangeGuestTokens.single, guestTokens.accessToken);
      expect(keys.clears, 1);
    });

    test('a sign-in without a guest keeps the device key', () async {
      api.exchangeResults.add(session);

      await auth.loginWithGoogle();

      expect(keys.clears, 0);
    });

    test('a guest whose token could not be sent keeps the device key',
        () async {
      api.guestResults.add(
        GuestSession(
          userId: 'g-1',
          isNew: true,
          tokens: SessionTokens(
            accessToken: _jwt(expiresIn: const Duration(hours: -1)),
            refreshToken: 'guest-refresh',
          ),
        ),
      );
      await auth.loginAsGuest(name: 'Tashi');
      api.refreshResults.add(const AuthApiException(500, 'unwell'));
      api.exchangeResults.add(session);

      var sends = 0;
      auth.beforeGuestSignIn = () async => sends++;

      await auth.loginWithGoogle();

      // Nothing moved, so the guest still exists on the backend; and with
      // no working guest session there was nothing to send first.
      expect(api.exchangeGuestTokens.single, isNull);
      expect(keys.clears, 0);
      expect(sends, 0);
      expect(store.tokens?.accessToken, session.accessToken);
    });

    test('a device key that cannot be forgotten does not stop the sign-in',
        () async {
      api.guestResults.add(guest());
      await auth.loginAsGuest(name: 'Tashi');
      keys.clearError = Exception('keychain locked');
      api.exchangeResults.add(session);

      final tokens = await auth.loginWithGoogle();

      expect(tokens.accessToken, session.accessToken);
      expect(store.tokens?.accessToken, session.accessToken);
    });

    test('a guest sends what the phone holds before the exchange', () async {
      api.guestResults.add(guest());
      await auth.loginAsGuest(name: 'Tashi');
      api.exchangeResults.add(session);
      final seen = <String?>[];
      auth.beforeGuestSignIn = () async {
        // Still the guest's session, and nothing exchanged yet.
        seen.add(store.tokens?.accessToken);
        expect(api.exchanges, isEmpty);
      };

      await auth.loginWithGoogle();

      expect(seen, [guestTokens.accessToken]);
      expect(api.exchanges, hasLength(1));
    });

    test('the guest session ending during the send does not cancel the '
        'sign-in', () async {
      api.guestResults.add(guest());
      await auth.loginAsGuest(name: 'Tashi');
      api.exchangeResults.add(session);
      // A request of the send found the guest gone (handleSessionExpired).
      auth.beforeGuestSignIn = auth.endGuestAccount;

      final tokens = await auth.loginWithGoogle();

      expect(tokens.accessToken, session.accessToken);
      expect(store.tokens?.accessToken, session.accessToken);
      // The guest is gone: nothing to carry over, and no key to forget.
      expect(api.exchangeGuestTokens.single, isNull);
      expect(keys.clears, 0);
    });

    test('a guest session renewed during the send carries the new token',
        () async {
      api.guestResults.add(guest());
      await auth.loginAsGuest(name: 'Tashi');
      api.exchangeResults.add(session);
      final renewed = SessionTokens(
        accessToken: _jwt(tag: 'renewed'),
        refreshToken: 'guest-refresh-2',
      );
      // A request of the send got a 401 and the guest was renewed.
      auth.beforeGuestSignIn = () async => store.tokens = renewed;

      await auth.loginWithGoogle();

      expect(api.exchangeGuestTokens.single, renewed.accessToken);
      expect(keys.clears, 1);
    });

    test('a guest session ending after the sign-in keeps the account',
        () async {
      api.guestResults.add(guest());
      await auth.loginAsGuest(name: 'Tashi');
      api.exchangeResults.add(session);
      await auth.loginWithGoogle();

      // A late answer to one of the guest's requests.
      await auth.endGuestAccount();

      expect(store.tokens?.accessToken, session.accessToken);
    });

    test('a guest signing in to an existing account is told once', () async {
      api.guestResults.add(guest());
      await auth.loginAsGuest(name: 'Tashi');
      // The backend merged the guest (u-1) into the account u-2.
      api.exchangeResults.add(
        SessionTokens(accessToken: _jwt(sub: 'u-2'), refreshToken: 'r-2'),
      );

      await auth.loginWithGoogle();

      expect(auth.takeGuestMergedIntoAccount(), isTrue);
      expect(auth.takeGuestMergedIntoAccount(), isFalse);
    });

    test('a guest who became a new account is told nothing', () async {
      api.guestResults.add(guest());
      await auth.loginAsGuest(name: 'Tashi');
      // A new account is the guest's own row: same user id.
      api.exchangeResults.add(session);

      await auth.loginWithGoogle();

      expect(auth.takeGuestMergedIntoAccount(), isFalse);
    });

    test('an account token whose id cannot be read tells nothing',
        () async {
      api.guestResults.add(guest());
      await auth.loginAsGuest(name: 'Tashi');
      api.exchangeResults.add(
        const SessionTokens(accessToken: 'not-a-jwt', refreshToken: 'r-2'),
      );

      await auth.loginWithGoogle();

      expect(auth.takeGuestMergedIntoAccount(), isFalse);
    });

    test('a sign-in without a guest is told nothing', () async {
      api.exchangeResults.add(
        SessionTokens(accessToken: _jwt(sub: 'u-2'), refreshToken: 'r-2'),
      );

      await auth.loginWithGoogle();

      expect(auth.takeGuestMergedIntoAccount(), isFalse);
    });

    test('a sign-in without a guest sends nothing first', () async {
      api.exchangeResults.add(session);
      var runs = 0;
      auth.beforeGuestSignIn = () async => runs++;

      await auth.loginWithGoogle();

      expect(runs, 0);
    });

    test('sending guest data that fails or hangs does not stop the sign-in',
        () async {
      api.guestResults.add(guest());
      await auth.loginAsGuest(name: 'Tashi');
      api.exchangeResults.addAll([session, session]);

      auth.beforeGuestSignIn = () async => throw Exception('offline');
      await auth.loginWithGoogle();
      expect(store.tokens?.accessToken, session.accessToken);

      // A guest again, whose send never answers.
      api.guestResults.add(guest());
      await auth.loginAsGuest(name: 'Tashi');
      auth
        ..beforeGuestSignInTimeout = const Duration(milliseconds: 50)
        ..beforeGuestSignIn = () => Completer<void>().future;
      await auth.loginWithGoogle();
      expect(store.tokens?.accessToken, session.accessToken);
      expect(api.exchanges, hasLength(2));
    });

    test('an account taken during sign-in is exchanged once more', () async {
      api.exchangeResults.addAll([
        const AuthApiException(409, AuthTokenApi.accountTakenDuringSignIn),
        session,
      ]);

      await auth.loginWithGoogle();

      expect(api.exchanges, hasLength(2));
      expect(store.tokens?.accessToken, session.accessToken);
    });

    test(
      'ending the guest account keeps guest mode, drops the session',
      () async {
        api.guestResults.add(guest());
        await auth.loginAsGuest(name: 'Tashi');

        await auth.endGuestAccount();

        expect(store.tokens, isNull);
        expect(await auth.isGuestAccount(), isFalse);
        expect(await auth.isGuestMode(), isTrue);
      },
    );
  });

  group('email and password', () {
    final guestTokens = SessionTokens(
      accessToken: _jwt(tag: 'guest', sub: 'g-1'),
      refreshToken: 'guest-refresh',
    );

    test('signs in and stores the session as an email sign-in', () async {
      api.emailResults.add(session);

      final tokens = await auth.loginWithEmail(
        email: ' pema@example.com ',
        password: 'secret-123',
      );

      expect(tokens.accessToken, session.accessToken);
      expect(store.tokens?.refreshToken, 'refresh-1');
      expect(api.emailCalls.single, (
        path: AuthTokenApi.passwordLoginPath,
        email: 'pema@example.com',
        password: 'secret-123',
      ));
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString(StorageKeys.signInMethod), 'email');
      expect(prefs.getString(StorageKeys.lastSignInMethod), 'email');
    });

    test('an email typed with capitals is tried in lower case when unknown',
        () async {
      api.emailResults.addAll([
        const AuthApiException(404, 'User not found'),
        session,
      ]);

      await auth.loginWithEmail(email: 'Pema@Example.com', password: 'pw');

      expect(api.emailCalls.map((c) => c.email), [
        'Pema@Example.com',
        'pema@example.com',
      ]);
      expect(store.tokens?.accessToken, session.accessToken);
    });

    for (final status in [401, 404]) {
      test('$status says only that the email or password is wrong', () async {
        api.emailResults.add(AuthApiException(status, 'nope'));

        await expectLater(
          auth.loginWithEmail(email: 'pema@example.com', password: 'pw'),
          throwsA(_authException(AuthService.invalidCredentialsCode)),
        );
        expect(store.tokens, isNull);
      });
    }

    test('no answer from the server is a network failure', () async {
      api.emailResults.add(
        DioException(
          requestOptions: RequestOptions(path: AuthTokenApi.passwordLoginPath),
          type: DioExceptionType.connectionError,
        ),
      );

      await expectLater(
        auth.loginWithEmail(email: 'pema@example.com', password: 'pw'),
        throwsA(_authException('network')),
      );
    });

    test('sign-up sends lower-case email and fills a missing last name',
        () async {
      api.emailResults.add(session);

      await auth.registerWithEmail(
        firstName: ' Pema ',
        lastName: '',
        email: ' Pema@Example.com',
        password: 'secret-123',
      );

      expect(api.emailCalls.single.path, AuthTokenApi.registerPath);
      expect(api.emailCalls.single.email, 'pema@example.com');
      expect(api.registeredNames.single, (first: 'Pema', last: 'Pema'));
      expect(store.tokens?.accessToken, session.accessToken);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString(StorageKeys.signInMethod), 'email');
    });

    test('sign-up with an email that has an account says so', () async {
      api.emailResults.add(const AuthApiException(409, 'User already exists'));

      await expectLater(
        auth.registerWithEmail(
          firstName: 'Pema',
          email: 'pema@example.com',
          password: 'secret-123',
        ),
        throwsA(_authException(AuthService.emailTakenCode)),
      );
    });

    test('sign-up with a password the backend refuses says so', () async {
      api.emailResults.add(
        const AuthApiException(
          400,
          'Password must be between 8 and 20 characters',
        ),
      );

      await expectLater(
        auth.registerWithEmail(
          firstName: 'Pema',
          email: 'pema@example.com',
          password: 'x' * 30,
        ),
        throwsA(_authException(AuthService.weakPasswordCode)),
      );
    });

    test('a guest signing in with email keeps the device key and sends what '
        'the phone holds first', () async {
      api.guestResults.add(
        GuestSession(userId: 'g-1', isNew: true, tokens: guestTokens),
      );
      await auth.loginAsGuest(name: 'Tashi');
      var sends = 0;
      auth.beforeGuestSignIn = () async => sends++;
      api.emailResults.add(session);

      await auth.loginWithEmail(email: 'pema@example.com', password: 'pw');

      // The backend's email calls cannot take the guest in, so the guest
      // stays where the device key can bring it back.
      expect(sends, 1);
      expect(keys.clears, 0);
      expect(auth.takeGuestMergedIntoAccount(), isFalse);
      expect(await auth.isGuestAccount(), isFalse);
      expect(store.tokens?.accessToken, session.accessToken);
    });

    group('password reset', () {
      test('asks the backend to email a link', () async {
        api.emailResults.add(null);

        await auth.requestPasswordReset(' pema@example.com ');

        expect(api.emailCalls.single, (
          path: AuthTokenApi.passwordResetPath,
          email: 'pema@example.com',
          password: null,
        ));
      });

      test('an unknown email answers the same as a known one', () async {
        api.emailResults.add(const AuthApiException(404, 'User not found'));

        await auth.requestPasswordReset('nobody@example.com');
      });

      test('an account without a password says how it signs in', () async {
        api.emailResults.add(
          const AuthApiException(400, 'Registration Source Mismatch'),
        );

        await expectLater(
          auth.requestPasswordReset('pema@gmail.com'),
          throwsA(_authException(AuthService.noPasswordCode)),
        );
      });
    });
  });
}
