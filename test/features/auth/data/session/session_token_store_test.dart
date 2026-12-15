import 'dart:convert';

import 'package:flutter_pecha/features/auth/data/session/session_token_store.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const storage = FlutterSecureStorage();
  const first = SessionTokens(accessToken: 'access-1', refreshToken: 'refresh-1');
  const second = SessionTokens(
    accessToken: 'access-2',
    refreshToken: 'refresh-2',
  );

  /// A build talking to the given server, prod unless said otherwise.
  SecureSessionTokenStore store({String server = 'production'}) =>
      SecureSessionTokenStore(storage: storage, server: server);

  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  test('nothing stored reads as no session', () async {
    expect(await store().read(), isNull);
  });

  test('a written pair is read back by a new store (next launch)', () async {
    await store().write(first);

    final tokens = await store().read();

    expect(tokens?.accessToken, 'access-1');
    expect(tokens?.refreshToken, 'refresh-1');
  });

  test('the pair is one stored value, so it is replaced whole', () async {
    final tokens = store();
    await tokens.write(first);
    await tokens.write(second);

    // One entry: there is no moment when one account's access token sits
    // beside another's refresh token.
    final all = await storage.readAll();
    expect(all.keys, [SecureSessionTokenStore.sessionKey]);
    expect(jsonDecode(all.values.single), {
      'access_token': 'access-2',
      'refresh_token': 'refresh-2',
      'server': 'production',
    });
  });

  test('clear removes the session for the next launch too', () async {
    final tokens = store();
    await tokens.write(first);

    await tokens.clear();

    expect(await tokens.read(), isNull);
    expect(await store().read(), isNull);
  });

  test('a stored value that is not a complete pair is no session', () async {
    for (final broken in [
      'not json',
      '[]',
      '{"access_token":"a","server":"production"}',
      '{"access_token":"","refresh_token":"r","server":"production"}',
      '{"access_token":"a","refresh_token":7,"server":"production"}',
    ]) {
      FlutterSecureStorage.setMockInitialValues({
        SecureSessionTokenStore.sessionKey: broken,
      });
      expect(await store().read(), isNull, reason: broken);
    }
  });

  test('later reads come from memory, not the keystore', () async {
    final tokens = store();
    await tokens.write(first);

    // Gone from the keystore behind the store's back.
    FlutterSecureStorage.setMockInitialValues({});

    expect((await tokens.read())?.accessToken, 'access-1');
  });

  group('a session names the server that issued it', () {
    /// A session as a build from before each server had its own entry saved
    /// it: under the shared [SecureSessionTokenStore.sessionKey].
    String legacy(String? server) => jsonEncode({
      'access_token': 'access-1',
      'refresh_token': 'refresh-1',
      if (server != null) 'server': server,
    });

    test('production keeps the entry it always had', () async {
      FlutterSecureStorage.setMockInitialValues({
        SecureSessionTokenStore.sessionKey: legacy('production'),
      });

      expect((await store().read())?.accessToken, 'access-1');
      expect(
        await storage.read(key: SecureSessionTokenStore.sessionKey),
        legacy('production'),
        reason: 'a store user\'s session is not moved or rewritten',
      );
    });

    test('each other server has an entry of its own', () async {
      await store(server: 'staging').write(first);
      await store(server: 'development').write(second);

      expect((await storage.readAll()).keys.toSet(), {
        'session_tokens.staging',
        'session_tokens.development',
      });
      expect((await store(server: 'staging').read())?.accessToken, 'access-1');
      expect(
        (await store(server: 'development').read())?.accessToken,
        'access-2',
      );
      expect(await store().read(), isNull);
    });

    test('switching builds keeps both sessions', () async {
      // Signed in on prod, then on the testing build installed over it, then
      // prod again: the Keychain keeps every entry across that.
      await store().write(first);
      await store(server: 'staging').write(second);

      expect((await store().read())?.accessToken, 'access-1');
      expect((await store(server: 'staging').read())?.accessToken, 'access-2');
    });

    test('clear ends only this server\'s session', () async {
      await store().write(first);
      await store(server: 'staging').write(second);

      await store().clear();

      expect(await store().read(), isNull);
      expect((await store(server: 'staging').read())?.accessToken, 'access-2');
    });

    test(
      'an older testing build\'s session is moved to its own entry',
      () async {
        FlutterSecureStorage.setMockInitialValues({
          SecureSessionTokenStore.sessionKey: legacy('staging'),
        });

        expect(
          (await store(server: 'staging').read())?.accessToken,
          'access-1',
        );
        expect(await storage.readAll(), {
          'session_tokens.staging': legacy('staging'),
        });
      },
    );

    test('a move that cannot be written keeps the shared entry', () async {
      FlutterSecureStorage.setMockInitialValues({
        SecureSessionTokenStore.sessionKey: legacy('staging'),
      });
      final failing = SecureSessionTokenStore(
        storage: const _WriteFailingStorage(),
        server: 'staging',
      );

      // Used from memory now, moved on a later launch.
      expect((await failing.read())?.accessToken, 'access-1');
      expect(
        await storage.read(key: SecureSessionTokenStore.sessionKey),
        legacy('staging'),
      );
    });

    test('signing out after a failed move does not come back', () async {
      FlutterSecureStorage.setMockInitialValues({
        SecureSessionTokenStore.sessionKey: legacy('staging'),
      });
      final failing = SecureSessionTokenStore(
        storage: const _WriteFailingStorage(),
        server: 'staging',
      );
      await failing.read();

      await failing.clear();

      expect(await store(server: 'staging').read(), isNull);
    });

    test('signing out leaves another server\'s shared entry', () async {
      FlutterSecureStorage.setMockInitialValues({
        SecureSessionTokenStore.sessionKey: legacy('production'),
        'session_tokens.staging': legacy('staging'),
      });

      await store(server: 'staging').clear();

      expect(
        await storage.read(key: SecureSessionTokenStore.sessionKey),
        legacy('production'),
      );
    });

    test(
      'a testing build leaves another server\'s shared entry alone',
      () async {
        FlutterSecureStorage.setMockInitialValues({
          SecureSessionTokenStore.sessionKey: legacy('production'),
        });

        expect(await store(server: 'staging').read(), isNull);
        expect(
          await storage.read(key: SecureSessionTokenStore.sessionKey),
          legacy('production'),
        );
      },
    );

    test('prod moves another server\'s session aside, not away', () async {
      // Signed in on an older testing build, then the store build is
      // installed over it.
      FlutterSecureStorage.setMockInitialValues({
        SecureSessionTokenStore.sessionKey: legacy('staging'),
      });

      expect(await store().read(), isNull);
      expect(await storage.readAll(), {
        'session_tokens.staging': legacy('staging'),
      });
      // Going back to the testing build finds it.
      expect((await store(server: 'staging').read())?.accessToken, 'access-1');
    });

    test('moving aside keeps a session the other server already has', () async {
      final newer = jsonEncode({
        'access_token': 'access-2',
        'refresh_token': 'refresh-2',
        'server': 'staging',
      });
      FlutterSecureStorage.setMockInitialValues({
        SecureSessionTokenStore.sessionKey: legacy('staging'),
        'session_tokens.staging': newer,
      });

      expect(await store().read(), isNull);
      expect(await storage.readAll(), {'session_tokens.staging': newer});
    });

    test(
      'a session saved before sessions named their server is removed',
      () async {
        FlutterSecureStorage.setMockInitialValues({
          SecureSessionTokenStore.sessionKey: legacy(null),
        });

        expect(await store().read(), isNull);
        expect(await storage.readAll(), isEmpty);
      },
    );

    test('the same server keeps its session', () async {
      await store(server: 'development').write(first);

      final tokens = await store(server: 'development').read();

      expect(tokens?.accessToken, 'access-1');
    });
  });
}

/// Reads and deletes as usual; every write fails, like a keystore that
/// cannot be written.
class _WriteFailingStorage extends FlutterSecureStorage {
  const _WriteFailingStorage();

  @override
  Future<void> write({
    required String key,
    required String? value,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    throw Exception('keystore write failed');
  }
}
