// Reinstall check, part 1 of 2 (card #1374): a fresh install enters as a
// guest, which makes a backend guest account with a session, and that session
// is saved in the Keychain under this server's own entry.
//
// Part 2 (reinstall_2_still_signed_in_test.dart) runs next. Flutter's test
// runner uninstalls the app after each run, so part 2 starts as the app does
// after being deleted and installed again on iOS: the Keychain is kept, the
// app's preferences and files are not. Run both, in this order:
//
//   ci/scripts/e2e.sh integration_test/reinstall_1_sign_in_test.dart \
//     integration_test/reinstall_2_still_signed_in_test.dart
//
// (An update keeps the preferences too, so it is the easier case; the runner
// cannot install one build over another without uninstalling.)

import 'package:flutter_pecha/env.dart';
import 'package:flutter_pecha/features/auth/auth_service.dart';
import 'package:flutter_pecha/features/auth/data/session/session_token_store.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/harness.dart';
import 'support/session.dart';

void main() {
  initBinding();

  testWidgets('a guest session is saved under its server\'s entry', (
    tester,
  ) async {
    await launchApp(tester);
    await waitFor(
      tester,
      find.text('Explore as a guest'),
      timeout: 30,
      reason: 'login screen',
    );
    await enterAsGuest(tester, name: 'Update');
    await wait(tester, 2);
    await shot('reinstall-1-signed-in');

    final inUse = await AuthService.instance.getCredentials();
    final saved = await savedSession();
    expect(saved, isNotNull, reason: 'the next launch must find a session');
    expect(saved!.refreshToken, inUse.refreshToken);

    // Under this server's own entry, not production's shared one.
    const raw = FlutterSecureStorage(
      iOptions: IOSOptions(accessibility: KeychainAccessibility.first_unlock),
    );
    expect(Env.environment, isNot('production'));
    expect(
      await raw.read(key: SecureSessionTokenStore.keyFor(Env.environment)),
      isNotNull,
    );
    expect(await raw.read(key: SecureSessionTokenStore.sessionKey), isNull);
  });
}
