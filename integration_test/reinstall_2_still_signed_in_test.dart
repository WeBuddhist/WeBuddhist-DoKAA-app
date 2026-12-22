// Reinstall check, part 2 of 2 (card #1374). Run right after
// reinstall_1_sign_in_test.dart, which signs in; see that file. The runner
// uninstalled part 1's build, so this one starts as after a delete and
// reinstall on iOS: the Keychain kept, preferences gone. The app must come
// back as the same guest, without onboarding again (card #1380).

import 'package:flutter_pecha/features/auth/auth_service.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/harness.dart';
import 'support/session.dart';

void main() {
  initBinding();

  testWidgets('after a reinstall the guest is still signed in', (tester) async {
    // Read before the app starts, so the app's own reads cannot add one.
    await loadTestEnv();
    final before = await savedSession();
    if (before == null) {
      fail(
        'No saved session: run reinstall_1_sign_in_test.dart first, on the same '
        'simulator, with nothing in between that wipes it.',
      );
    }

    await launchApp(tester, freshInstall: false);
    await waitFor(
      tester,
      mainTabs,
      timeout: 30,
      reason: 'main tabs, without signing in again',
    );
    await wait(tester, 2);
    await shot('reinstall-2-still-signed-in');

    expect(onboardingStart, findsNothing);
    // The same guest, not a new one made at launch. The tokens are new: a
    // guest's are renewed at each launch.
    final inUse = await AuthService.instance.getCredentials();
    expect(accountOf(inUse), accountOf(before));
    expect(await AuthService.instance.isGuestAccount(), isTrue);
    expect((await savedSession())?.refreshToken, inUse.refreshToken);
  });
}
