// Helpers for the tests that check the login is kept: entering as a guest
// and reading the saved session the way the next launch of the app will.

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_pecha/env.dart';
import 'package:flutter_pecha/features/auth/data/session/session_token_store.dart';
import 'package:flutter_pecha/features/home/presentation/screens/main_navigation_screen.dart';
import 'package:flutter_pecha/features/onboarding/presentation/screens/onboarding_screen_guest_name.dart';
import 'package:flutter_pecha/features/onboarding/presentation/screens/onboarding_screen_language.dart';
import 'package:flutter_pecha/features/onboarding/presentation/screens/onboarding_screen_live_events.dart';
import 'package:flutter_pecha/features/onboarding/presentation/screens/onboarding_screen_tradition.dart';
import 'package:flutter_pecha/features/onboarding/presentation/widgets/onboarding_checkbox_option.dart';
import 'package:flutter_pecha/features/onboarding/presentation/widgets/onboarding_choice_scaffold.dart';
import 'package:flutter_test/flutter_test.dart';

import 'harness.dart';

/// The main tabs: what a signed-in person (or a guest) lands on.
final mainTabs = find.byType(MainNavigationBottomBar);

/// The session saved for the server the tests use, read from the device's
/// Keychain by a new store, as the next launch of the app reads it.
Future<SessionTokens?> savedSession() =>
    SecureSessionTokenStore(server: Env.environment).read();

/// Whose session [tokens] are: the backend's user id. Unlike the tokens, it
/// stays the same when they are renewed.
String accountOf(SessionTokens tokens) {
  final payload = tokens.accessToken.split('.')[1];
  final claims = jsonDecode(
    utf8.decode(base64Url.decode(base64Url.normalize(payload))),
  );
  return (claims as Map<String, dynamic>)['sub'] as String;
}

/// The first page of a fresh install: onboarding, whichever page it opens on.
final onboardingStart = find.byType(OnboardingChoiceScaffold);

/// Goes through onboarding as someone new, without an event, gives [name],
/// and waits for the main tabs.
Future<void> enterAsGuest(WidgetTester tester, {String name = 'E2E'}) async {
  await waitFor(tester, onboardingStart, timeout: 30, reason: 'onboarding');
  await wait(tester, 2); // The list of events goes away when there are none.
  if (find.byType(OnboardingScreenLiveEvents).evaluate().isNotEmpty) {
    await _continueFrom(tester, find.byType(OnboardingScreenLiveEvents));
  }
  await _continueFrom(tester, find.byType(OnboardingScreenLanguage));
  final traditions = find.byType(OnboardingCheckboxOption);
  await waitFor(tester, traditions, timeout: 30, reason: 'traditions');
  await tapIt(tester, traditions.first);
  await _continueFrom(tester, find.byType(OnboardingScreenTradition));
  final namePage = find.byType(OnboardingScreenGuestName);
  await waitFor(tester, namePage, timeout: 30, reason: 'name page');
  await tester.enterText(
    find.descendant(of: namePage, matching: find.byType(TextField)),
    name,
  );
  await wait(tester, 0.5);
  await _continueFrom(tester, namePage);
  await waitFor(tester, mainTabs, timeout: 30, reason: 'main tabs');
}

/// Taps the pill of an onboarding [page] once it is there.
Future<void> _continueFrom(WidgetTester tester, Finder page) async {
  await waitFor(tester, page, timeout: 30, reason: '$page');
  await tapIt(
    tester,
    find.descendant(of: page, matching: find.byType(ElevatedButton)),
    settle: 1.5,
  );
}
