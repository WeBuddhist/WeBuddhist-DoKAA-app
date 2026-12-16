import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_pecha/features/auth/data/session/auth_token_api.dart';
import 'package:flutter_test/flutter_test.dart';

/// Answers every request with [status] and [body], or throws [error].
class _Adapter implements HttpClientAdapter {
  int status = 200;
  Object? body;
  DioException? error;
  final List<RequestOptions> requests = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    if (error != null) throw error!;
    return ResponseBody.fromString(
      jsonEncode(body),
      status,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  late _Adapter adapter;
  late AuthTokenApi api;

  setUp(() {
    adapter = _Adapter();
    api = AuthTokenApi(
      Dio(BaseOptions(baseUrl: 'https://api.test/api/v1'))
        ..httpClientAdapter = adapter,
    );
  });

  TypeMatcher<AuthApiException> apiException(int status) =>
      isA<AuthApiException>().having((e) => e.statusCode, 'status', status);

  group('exchangeFirebaseToken', () {
    test('posts the token and reads the session from `auth`', () async {
      adapter.body = {
        'user_id': 'u-1',
        'email': 'tenzin@example.com',
        'message': 'Authentication successful',
        'user': {'name': 'Tenzin Dolma'},
        'auth': {
          'access_token': 'access',
          'refresh_token': 'refresh',
          'token_type': 'Bearer',
        },
      };

      final tokens = await api.exchangeFirebaseToken(
        firebaseToken: 'firebase',
        firstName: ' Tenzin ',
        lastName: 'Dolma',
      );

      expect(tokens.accessToken, 'access');
      expect(tokens.refreshToken, 'refresh');
      final request = adapter.requests.single;
      expect(request.path, '/auth/firebase/exchange');
      expect(request.data, {
        'firebase_token': 'firebase',
        'first_name': 'Tenzin',
        'last_name': 'Dolma',
      });
    });

    test('leaves out names it does not have', () async {
      adapter.body = {
        'auth': {'access_token': 'a', 'refresh_token': 'r'},
      };

      await api.exchangeFirebaseToken(firebaseToken: 'firebase', lastName: ' ');

      expect(adapter.requests.single.data, {'firebase_token': 'firebase'});
    });

    for (final detail in [
      'First name and last name are required for a new profile',
      'First name and last name are required for a new phone profile',
    ]) {
      test('422 "$detail" asks for names', () async {
        adapter
          ..status = 422
          ..body = {'detail': detail};

        await expectLater(
          api.exchangeFirebaseToken(firebaseToken: 'firebase'),
          throwsA(isA<ProfileNamesRequiredException>()),
        );
      });
    }

    test('a validation 422 is an ordinary refusal', () async {
      adapter
        ..status = 422
        ..body = {
          'detail': [
            {'loc': ['body', 'firebase_token'], 'msg': 'Field required'},
          ],
        };

      await expectLater(
        api.exchangeFirebaseToken(firebaseToken: 'firebase'),
        throwsA(apiException(422)),
      );
    });

    test('401 and 403 carry their status and detail', () async {
      adapter
        ..status = 401
        ..body = {'detail': 'Invalid Firebase token'};
      await expectLater(
        api.exchangeFirebaseToken(firebaseToken: 'firebase'),
        throwsA(
          apiException(
            401,
          ).having((e) => e.detail, 'detail', 'Invalid Firebase token'),
        ),
      );

      adapter.status = 403;
      await expectLater(
        api.exchangeFirebaseToken(firebaseToken: 'firebase'),
        throwsA(apiException(403)),
      );
    });

    test('a 200 without tokens is refused, not stored', () async {
      adapter.body = {
        'auth': {'access_token': 'a'},
      };

      await expectLater(
        api.exchangeFirebaseToken(firebaseToken: 'firebase'),
        throwsA(isA<AuthApiException>()),
      );
    });

    test('no answer from the server stays a DioException', () async {
      adapter.error = DioException(
        requestOptions: RequestOptions(path: '/auth/firebase/exchange'),
        type: DioExceptionType.connectionError,
      );

      await expectLater(
        api.exchangeFirebaseToken(firebaseToken: 'firebase'),
        throwsA(isA<DioException>()),
      );
    });
  });

  group('refreshAccessToken', () {
    test('posts the refresh token as `token`', () async {
      adapter.body = {'access_token': 'new-access', 'token_type': 'Bearer'};

      expect(await api.refreshAccessToken('refresh'), 'new-access');
      final request = adapter.requests.single;
      expect(request.path, '/auth/refresh-token');
      expect(request.data, {'token': 'refresh'});
    });

    test('401 carries the backend detail', () async {
      adapter
        ..status = 401
        ..body = {'detail': 'Refresh token expired'};

      await expectLater(
        api.refreshAccessToken('refresh'),
        throwsA(
          apiException(
            401,
          ).having((e) => e.detail, 'detail', 'Refresh token expired'),
        ),
      );
    });

    test('a 200 without an access token is refused', () async {
      adapter.body = {'token_type': 'Bearer'};

      await expectLater(
        api.refreshAccessToken('refresh'),
        throwsA(isA<AuthApiException>()),
      );
    });

    test('no answer from the server stays a DioException', () async {
      adapter.error = DioException(
        requestOptions: RequestOptions(path: '/auth/refresh-token'),
        type: DioExceptionType.connectionTimeout,
      );

      await expectLater(
        api.refreshAccessToken('refresh'),
        throwsA(isA<DioException>()),
      );
    });
  });

  group('email and password', () {
    /// What `/auth/login` and `/auth/register` answer (UserLoginResponse).
    const loginResponse = {
      'user': {'name': 'Pema Lhamo', 'avatar_url': null},
      'auth': {
        'access_token': 'access',
        'refresh_token': 'refresh',
        'token_type': 'Bearer',
      },
    };

    test('sign-in posts email and password and reads the session', () async {
      adapter.body = loginResponse;

      final tokens = await api.loginWithPassword(
        email: 'pema@example.com',
        password: 'secret-123',
      );

      expect(tokens.accessToken, 'access');
      expect(tokens.refreshToken, 'refresh');
      final request = adapter.requests.single;
      expect(request.method, 'POST');
      expect(request.path, '/auth/login');
      expect(request.data, {
        'email': 'pema@example.com',
        'password': 'secret-123',
      });
    });

    for (final (status, detail) in [
      (404, 'User not found'),
      (401, 'Invalid email or password'),
    ]) {
      test('sign-in $status carries its status and detail', () async {
        adapter
          ..status = status
          ..body = {'detail': detail};

        await expectLater(
          api.loginWithPassword(email: 'pema@example.com', password: 'pw'),
          throwsA(
            apiException(status).having((e) => e.detail, 'detail', detail),
          ),
        );
      });
    }

    test('sign-in 200 without tokens is refused, not stored', () async {
      adapter.body = {
        'user': {'name': 'Pema'},
      };

      await expectLater(
        api.loginWithPassword(email: 'pema@example.com', password: 'pw'),
        throwsA(apiException(200)),
      );
    });

    test(
      'sign-up posts the backend\'s field names and reads the session',
      () async {
        adapter
          ..status = 201
          ..body = loginResponse;

        final tokens = await api.registerWithPassword(
          firstName: 'Pema',
          lastName: 'Lhamo',
          email: 'pema@example.com',
          password: 'secret-123',
        );

        expect(tokens.accessToken, 'access');
        final request = adapter.requests.single;
        expect(request.path, '/auth/register');
        // CreateUserRequest: `firstname` and `lastname`, not `first_name`.
        expect(request.data, {
          'firstname': 'Pema',
          'lastname': 'Lhamo',
          'email': 'pema@example.com',
          'password': 'secret-123',
        });
      },
    );

    test('sign-up 409 and 400 carry their status and detail', () async {
      adapter
        ..status = 409
        ..body = {'detail': 'User already exists'};
      await expectLater(
        api.registerWithPassword(
          firstName: 'Pema',
          lastName: 'Lhamo',
          email: 'pema@example.com',
          password: 'secret-123',
        ),
        throwsA(
          apiException(
            409,
          ).having((e) => e.detail, 'detail', 'User already exists'),
        ),
      );

      adapter
        ..status = 400
        ..body = {'detail': 'Password must be between 8 and 20 characters'};
      await expectLater(
        api.registerWithPassword(
          firstName: 'Pema',
          lastName: 'Lhamo',
          email: 'pema@example.com',
          password: 'x',
        ),
        throwsA(apiException(400)),
      );
    });

    test('a validation 422 has no text detail', () async {
      adapter
        ..status = 422
        ..body = {
          'detail': [
            {
              'loc': ['body', 'firstname'],
              'msg': 'Field required',
            },
          ],
        };

      await expectLater(
        api.registerWithPassword(
          firstName: 'Pema',
          lastName: 'Lhamo',
          email: 'pema@example.com',
          password: 'secret-123',
        ),
        throwsA(apiException(422).having((e) => e.detail, 'detail', isNull)),
      );
    });

    test('reset posts the email and takes the empty 202', () async {
      adapter
        ..status = 202
        ..body = null;

      await api.requestPasswordReset('pema@example.com');

      final request = adapter.requests.single;
      expect(request.path, '/auth/request-reset-password');
      expect(request.data, {'email': 'pema@example.com'});
    });

    test('reset 404 and 400 carry their status', () async {
      adapter
        ..status = 404
        ..body = {'detail': 'User not found'};
      await expectLater(
        api.requestPasswordReset('nobody@example.com'),
        throwsA(apiException(404)),
      );

      adapter
        ..status = 400
        ..body = {'detail': 'Registration Source Mismatch'};
      await expectLater(
        api.requestPasswordReset('pema@gmail.com'),
        throwsA(apiException(400)),
      );
    });

    test('no answer from the server stays a DioException', () async {
      adapter.error = DioException(
        requestOptions: RequestOptions(path: '/auth/login'),
        type: DioExceptionType.connectionTimeout,
      );

      await expectLater(
        api.loginWithPassword(email: 'pema@example.com', password: 'pw'),
        throwsA(isA<DioException>()),
      );
      await expectLater(
        api.requestPasswordReset('pema@example.com'),
        throwsA(isA<DioException>()),
      );
    });
  });
}
