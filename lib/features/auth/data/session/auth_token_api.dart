import 'package:dio/dio.dart';
import 'package:flutter_pecha/features/auth/data/session/session_token_store.dart';

/// The backend answered a token call with an error status.
class AuthApiException implements Exception {
  const AuthApiException(this.statusCode, this.detail, {this.retryAfter});

  final int statusCode;

  /// FastAPI's `detail` when it is text.
  final String? detail;

  /// The `Retry-After` header of a 429, when it gave seconds.
  final Duration? retryAfter;

  @override
  String toString() => 'AuthApiException($statusCode): ${detail ?? ''}';
}

/// The exchange refused a new account because it has no first and last name
/// yet. Resend the same Firebase token with both.
class ProfileNamesRequiredException implements Exception {
  const ProfileNamesRequiredException();

  @override
  String toString() => 'ProfileNamesRequiredException';
}

/// What `POST /auth/guest` answered: a guest's session.
class GuestSession {
  const GuestSession({
    required this.userId,
    required this.isNew,
    required this.tokens,
    this.name,
  });

  final String userId;

  /// The call made the guest; false when the device key brought back one
  /// made before.
  final bool isNew;

  final SessionTokens tokens;

  /// The guest's first name, when the backend sent it.
  final String? name;
}

/// The backend calls that mint session tokens. They run on a Dio without
/// the auth and retry interceptors: a 401 here is an answer, not a reason to
/// refresh.
class AuthTokenApi {
  AuthTokenApi(this._dio);

  static const exchangePath = '/auth/firebase/exchange';
  static const refreshPath = '/auth/refresh-token';
  static const guestPath = '/auth/guest';
  static const passwordLoginPath = '/auth/login';
  static const registerPath = '/auth/register';
  static const passwordResetPath = '/auth/request-reset-password';

  /// `detail` codes of the guest calls (backend `guest_service`).
  static const guestNameRequired = 'GUEST_NAME_REQUIRED';
  static const tooManyGuestSignups = 'TOO_MANY_GUEST_SIGNUPS';
  static const accountTakenDuringSignIn = 'ACCOUNT_TAKEN_DURING_SIGN_IN';

  /// 422 detail for a new account without names: Google and Apple sign-ins
  /// get the first, phone sign-ins the second.
  static const _namesRequiredDetails = {
    'first name and last name are required for a new profile',
    'first name and last name are required for a new phone profile',
  };

  final Dio _dio;

  /// Swaps a fresh Firebase ID token for the backend's tokens.
  ///
  /// [guestToken] is the access token of the guest signing in: the backend
  /// moves what the guest joined to the account (or makes the guest the
  /// account). A stale one is ignored there, so it never stops a sign-in.
  Future<SessionTokens> exchangeFirebaseToken({
    required String firebaseToken,
    String? firstName,
    String? lastName,
    String? guestToken,
  }) async {
    final first = firstName?.trim() ?? '';
    final last = lastName?.trim() ?? '';
    try {
      final response = await _dio.post<dynamic>(
        exchangePath,
        data: {
          'firebase_token': firebaseToken,
          if (first.isNotEmpty) 'first_name': first,
          if (last.isNotEmpty) 'last_name': last,
          if (guestToken != null && guestToken.isNotEmpty)
            'guest_token': guestToken,
        },
      );
      return _tokensFrom(response.data);
    } on DioException catch (e) {
      final failure = _apiFailure(e);
      if (failure == null) rethrow;
      if (failure.statusCode == 422 &&
          _namesRequiredDetails.contains(
            failure.detail?.trim().toLowerCase(),
          )) {
        throw const ProfileNamesRequiredException();
      }
      throw failure;
    }
  }

  /// Signs in with an email and password, the same call the website makes.
  /// The backend answers 404 for an email it has no account for and 401 for
  /// a wrong password, or an account that has none (made with Google, Apple
  /// or phone).
  Future<SessionTokens> loginWithPassword({
    required String email,
    required String password,
  }) =>
      _postForTokens(passwordLoginPath, {'email': email, 'password': password});

  /// Makes an account that signs in with [email] and [password], and signs
  /// it in. It works at once: like the website, the email is not verified
  /// first. 409 when the email already has an account.
  Future<SessionTokens> registerWithPassword({
    required String firstName,
    required String lastName,
    required String email,
    required String password,
  }) => _postForTokens(registerPath, {
    'firstname': firstName,
    'lastname': lastName,
    'email': email,
    'password': password,
  });

  /// Emails a link to set a new password; the link opens the website. 404
  /// when the email has no account, 400 when its account has no password
  /// (made with Google, Apple or phone).
  Future<void> requestPasswordReset(String email) async {
    try {
      await _dio.post<dynamic>(passwordResetPath, data: {'email': email});
    } on DioException catch (e) {
      final failure = _apiFailure(e);
      if (failure == null) rethrow;
      throw failure;
    }
  }

  Future<SessionTokens> _postForTokens(
    String path,
    Map<String, Object?> body,
  ) async {
    try {
      final response = await _dio.post<dynamic>(path, data: body);
      return _tokensFrom(response.data);
    } on DioException catch (e) {
      final failure = _apiFailure(e);
      if (failure == null) rethrow;
      throw failure;
    }
  }

  /// Makes a guest for [deviceKey], or brings back the one it made before.
  /// [name] is needed only to make one: without it a new key is refused
  /// with 400 [guestNameRequired].
  Future<GuestSession> loginGuest({
    required String deviceKey,
    String? name,
  }) async {
    final trimmed = name?.trim() ?? '';
    try {
      final response = await _dio.post<dynamic>(
        guestPath,
        data: {
          'device_key': deviceKey,
          if (trimmed.isNotEmpty) 'name': trimmed,
        },
      );
      final data = response.data;
      final userId = data is Map ? data['user_id'] : null;
      if (userId is! String || userId.isEmpty) {
        throw const AuthApiException(200, 'Guest response malformed');
      }
      final user = data['user'];
      final userName = user is Map ? user['name'] : null;
      return GuestSession(
        userId: userId,
        isNew: data['is_new'] == true,
        tokens: _tokensFrom(data),
        name: userName is String && userName.isNotEmpty ? userName : null,
      );
    } on DioException catch (e) {
      final failure = _apiFailure(e);
      if (failure == null) rethrow;
      throw failure;
    }
  }

  /// A new access token for [refreshToken]. The refresh token itself is not
  /// renewed by the backend.
  Future<String> refreshAccessToken(String refreshToken) async {
    try {
      final response = await _dio.post<dynamic>(
        refreshPath,
        data: {'token': refreshToken},
      );
      final data = response.data;
      final accessToken = data is Map ? data['access_token'] : null;
      if (accessToken is! String || accessToken.isEmpty) {
        throw const AuthApiException(200, 'Token response malformed');
      }
      return accessToken;
    } on DioException catch (e) {
      final failure = _apiFailure(e);
      if (failure == null) rethrow;
      throw failure;
    }
  }

  /// The session tokens of an exchange or guest response (`auth`).
  static SessionTokens _tokensFrom(Object? data) {
    final auth = data is Map ? data['auth'] : null;
    final accessToken = auth is Map ? auth['access_token'] : null;
    final refreshToken = auth is Map ? auth['refresh_token'] : null;
    if (accessToken is! String ||
        accessToken.isEmpty ||
        refreshToken is! String ||
        refreshToken.isEmpty) {
      throw const AuthApiException(200, 'Token response malformed');
    }
    return SessionTokens(accessToken: accessToken, refreshToken: refreshToken);
  }

  /// null when the server never answered (offline, timeout): not a verdict.
  AuthApiException? _apiFailure(DioException e) {
    final statusCode = e.response?.statusCode;
    if (statusCode == null) return null;
    final data = e.response?.data;
    final detail = data is Map ? data['detail'] : null;
    final retryAfter = int.tryParse(
      e.response?.headers.value('retry-after') ?? '',
    );
    return AuthApiException(
      statusCode,
      detail is String ? detail : null,
      retryAfter: retryAfter == null ? null : Duration(seconds: retryAfter),
    );
  }
}
