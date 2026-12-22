// Reinstall check, part 2 of 2 (card #1374). Run right after
// reinstall_1_sign_in_test.dart, which signs in; see that file. The runner
// uninstalled part 1's build, so this one starts as after a delete and
// reinstall on iOS: the Keychain kept, preferences gone. The app must come
// back signed in, as the same guest, without onboarding again. The tokens are
// new: the app asks the backend for the device's guest again at that launch.

import 'package:flutter_pecha/features/auth/auth_service.dart';
import 'package:flutter_pecha/features/more/presentation/providers/sign_in_account_provider.dart'
    show decodeJwtClaims;
import 'package:flutter_test/flutter_test.dart';

import 'support/harness.dart';
import 'support/session.dart';

void main() {
  initBinding();

  testWidgets('after a reinstall the app is still signed in', (tester) async {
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
    // The same guest, not a new one made at launch, and known to be a guest.
    final guestId = _accountId(before.accessToken);
    expect(guestId, isNotNull, reason: 'part 1 saved a token without an id');
    final inUse = await AuthService.instance.getCredentials();
    expect(_accountId(inUse.accessToken), guestId);
    expect(await AuthService.instance.isGuestAccount(), isTrue);
    // The session in use is the one the next launch finds.
    expect((await savedSession())?.refreshToken, inUse.refreshToken);
  });
}

/// The backend's id of the account [accessToken] was made for.
String? _accountId(String accessToken) =>
    decodeJwtClaims(accessToken)?['sub'] as String?;
