// The session store on the device's real Keychain (Android: secure storage),
// with the options the app ships with, not the unit tests' in-memory fake.
// No server is needed. Card #1374.
//
// It removes the saved sessions it touches: don't run it between the two
// reinstall tests (reinstall_1_*, reinstall_2_*).

import 'dart:convert';

import 'package:flutter_pecha/features/auth/data/session/session_token_store.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/harness.dart';

/// The store's own options, so these reads see the same Keychain items.
const _raw = FlutterSecureStorage(
  iOptions: IOSOptions(accessibility: KeychainAccessibility.first_unlock),
  aOptions: AndroidOptions(resetOnError: false),
);

const _servers = ['production', 'staging', 'development'];

const _prod = SessionTokens(accessToken: 'prod-a', refreshToken: 'prod-r');
const _testing = SessionTokens(accessToken: 'test-a', refreshToken: 'test-r');

/// A new store: what the next launch of a build for [server] reads with.
SecureSessionTokenStore _launch(String server) =>
    SecureSessionTokenStore(server: server);

Future<void> _removeAll() async {
  for (final server in _servers) {
    await _raw.delete(key: SecureSessionTokenStore.keyFor(server));
  }
}

void main() {
  initBinding();

  setUp(_removeAll);
  tearDown(_removeAll);

  testWidgets('switching between testing and store builds keeps both logins', (
    tester,
  ) async {
    // Signed in on the store build, then on a TestFlight build installed
    // over it, then the store build again.
    await _launch('production').write(_prod);
    expect(await _launch('staging').read(), isNull);
    await _launch('staging').write(_testing);

    expect((await _launch('production').read())?.accessToken, 'prod-a');
    expect((await _launch('staging').read())?.accessToken, 'test-a');
    expect(
      await _raw.read(key: 'session_tokens'),
      contains('"server":"production"'),
      reason: 'the store build keeps the entry it has always used',
    );
  });

  testWidgets('a testing login left by an older build is kept', (tester) async {
    // A TestFlight build from before this change kept its login in the
    // shared entry; the store build is installed over it.
    await _raw.write(
      key: SecureSessionTokenStore.sessionKey,
      value: jsonEncode({
        'access_token': 'test-a',
        'refresh_token': 'test-r',
        'server': 'staging',
      }),
    );

    expect(await _launch('production').read(), isNull);
    expect(await _raw.read(key: SecureSessionTokenStore.sessionKey), isNull);
    // Back on a testing build: still signed in.
    expect((await _launch('staging').read())?.refreshToken, 'test-r');
  });

  testWidgets('signing out on one build keeps the other build signed in', (
    tester,
  ) async {
    await _launch('production').write(_prod);
    await _launch('staging').write(_testing);

    await _launch('staging').clear();

    expect(await _launch('staging').read(), isNull);
    expect((await _launch('production').read())?.accessToken, 'prod-a');
  });
}
