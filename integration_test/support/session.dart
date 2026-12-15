// Helpers for the tests that check the login is kept: entering as a guest
// and reading the saved session the way the next launch of the app will.

import 'package:flutter/material.dart';
import 'package:flutter_pecha/env.dart';
import 'package:flutter_pecha/features/auth/data/session/session_token_store.dart';
import 'package:flutter_pecha/features/auth/presentation/widgets/guest_name_sheet.dart';
import 'package:flutter_pecha/features/home/presentation/screens/main_navigation_screen.dart';
import 'package:flutter_test/flutter_test.dart';

import 'harness.dart';

/// The main tabs: what a signed-in person (or a guest) lands on.
final mainTabs = find.byType(MainNavigationBottomBar);

/// The session saved for the server the tests use, read from the device's
/// Keychain by a new store, as the next launch of the app reads it.
Future<SessionTokens?> savedSession() =>
    SecureSessionTokenStore(server: Env.environment).read();

/// Taps "Explore as a guest" on the login screen, gives the guest name if
/// asked (since #1270), and waits for the main tabs.
Future<void> enterAsGuest(WidgetTester tester, {String name = 'E2E'}) async {
  await tapIt(tester, find.text('Explore as a guest'));
  // The sheet opens only after the server answers: wait for it or the tabs.
  final nameSheet = find.byType(GuestNameSheet);
  await waitFor(
    tester,
    find.byWidgetPredicate(
      (w) => w is GuestNameSheet || w is MainNavigationBottomBar,
    ),
    timeout: 30,
    reason: 'guest name sheet or main tabs',
  );
  if (nameSheet.evaluate().isNotEmpty) {
    await wait(tester, 1); // Let the sheet finish sliding up.
    await tester.enterText(
      find.descendant(of: nameSheet, matching: find.byType(TextField)),
      name,
    );
    await wait(tester, 0.5);
    await tapIt(
      tester,
      find.descendant(of: nameSheet, matching: find.byType(FilledButton)),
      settle: 3,
    );
  }
  await waitFor(tester, mainTabs, timeout: 30, reason: 'main tabs');
}
