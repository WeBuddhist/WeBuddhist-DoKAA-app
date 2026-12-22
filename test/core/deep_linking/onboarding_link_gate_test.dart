import 'package:flutter/material.dart';
import 'package:flutter_pecha/core/deep_linking/deep_link_router.dart';
import 'package:flutter_pecha/core/deep_linking/onboarding_event_link.dart';
import 'package:flutter_pecha/core/deep_linking/onboarding_link_gate.dart';
import 'package:flutter_pecha/features/auth/presentation/providers/auth_notifier.dart';
import 'package:flutter_pecha/features/auth/presentation/providers/state_providers.dart';
import 'package:flutter_pecha/features/auth/presentation/state/auth_state.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

class _Auth extends StateNotifier<AuthState> implements AuthNotifier {
  _Auth(super.state);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  group('OnboardingEventLink', () {
    OnboardingEventLink? read(String uri) =>
        OnboardingEventLink.fromUri(Uri.parse(uri));

    test('reads event links of both kinds, with their language', () {
      expect(
        read('webuddhist://events/e1'),
        const OnboardingEventLink(eventId: 'e1'),
      );
      expect(
        read('https://webuddhist.com/open/events/e1?space=s1&lang=zh'),
        const OnboardingEventLink(eventId: 'e1', language: 'zh'),
      );
    });

    test('is null for any other link', () {
      expect(read('webuddhist://group/g1'), isNull);
      expect(read('webuddhist://events'), isNull);
      expect(read('https://webuddhist.com/open/texts/t1'), isNull);
      expect(read('https://example.com/open/events/e1'), isNull);
    });
  });

  ProviderContainer containerFor(AuthState state) {
    final container = ProviderContainer(
      overrides: [authProvider.overrideWith((ref) => _Auth(state))],
    );
    addTearDown(container.dispose);
    return container;
  }

  const newGuest = AuthState(
    isLoggedIn: true,
    isGuestAccount: true,
    hasCompletedOnboarding: false,
  );

  test('before onboarding, an event link starts it and others wait', () {
    final container = containerFor(newGuest);
    final gate = OnboardingLinkGate(container.read);

    expect(
      gate.keep(Uri.parse('webuddhist://events/e1'), opensOnlyHome: false),
      isTrue,
    );
    expect(container.read(onboardingEventLinkProvider)?.eventId, 'e1');
    expect(container.read(linkKeptForAfterOnboardingProvider), isNull);

    // The whole link: its location would not say which plan or day.
    final plan = Uri.parse('https://webuddhist.com/open/plan/p1/day/3?lang=bo');
    expect(gate.keep(plan, opensOnlyHome: false), isTrue);
    expect(container.read(linkKeptForAfterOnboardingProvider), plan);

    // Onboarding ends on Home anyway, so this does not take its place.
    final home = Uri.parse('webuddhist://home');
    expect(gate.keep(home, opensOnlyHome: true), isTrue);
    expect(container.read(linkKeptForAfterOnboardingProvider), plan);
  });

  test('once onboarded, links open as before', () {
    for (final state in const [
      AuthState(isLoggedIn: true, hasCompletedOnboarding: true),
      // Unknown, as offline: never held back.
      AuthState(isLoggedIn: true),
      AuthState(isLoggedIn: true, isGuest: true),
    ]) {
      final container = containerFor(state);
      expect(
        OnboardingLinkGate(
          container.read,
        ).keep(Uri.parse('webuddhist://events/e1'), opensOnlyHome: false),
        isFalse,
      );
      expect(container.read(onboardingEventLinkProvider), isNull);
    }
  });

  testWidgets('a kept link opens nothing', (tester) async {
    final router = GoRouter(
      initialLocation: '/onboarding',
      routes: [
        GoRoute(path: '/onboarding', builder: (_, __) => const Text('start')),
        GoRoute(path: '/home/events/:id', builder: (_, __) => const Text('e')),
      ],
    );
    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    final kept = <Uri>[];
    final onlyHome = <bool>[];

    final links = [
      for (final link in const [
        'webuddhist://events/e1',
        // Both are shown on Home, which their location alone would say.
        'https://webuddhist.com/open/reels/r1',
        'webuddhist://more',
        'webuddhist://home',
      ])
        Uri.parse(link),
    ];
    for (final link in links) {
      final handled = DeepLinkRouter.route(
        link,
        router,
        source: 'test',
        onboardingGate: (uri, {required opensOnlyHome}) {
          kept.add(uri);
          onlyHome.add(opensOnlyHome);
          return true;
        },
      );
      expect(handled, isTrue);
    }
    await tester.pumpAndSettle();

    expect(kept, links);
    expect(onlyHome, [false, false, false, true]);
    expect(find.text('start'), findsOneWidget);
  });
}
