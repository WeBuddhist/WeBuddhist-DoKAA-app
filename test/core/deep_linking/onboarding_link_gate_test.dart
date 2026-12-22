import 'package:flutter/material.dart';
import 'package:flutter_pecha/core/config/router/pending_route_provider.dart';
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
      gate.keep(Uri.parse('webuddhist://events/e1'), '/home/events/e1'),
      isTrue,
    );
    expect(container.read(onboardingEventLinkProvider)?.eventId, 'e1');
    expect(container.read(pendingRouteProvider), isNull);

    expect(
      gate.keep(Uri.parse('webuddhist://group/g1'), '/home/group/g1'),
      isTrue,
    );
    expect(container.read(pendingRouteProvider), '/home/group/g1');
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
        ).keep(Uri.parse('webuddhist://events/e1'), '/home/events/e1'),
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
    final kept = <String>[];

    final handled = DeepLinkRouter.route(
      Uri.parse('webuddhist://events/e1'),
      router,
      source: 'test',
      onboardingGate: (uri, location) {
        kept.add(location);
        return true;
      },
    );
    await tester.pumpAndSettle();

    expect(handled, isTrue);
    expect(kept.single, contains('e1'));
    expect(find.text('start'), findsOneWidget);
  });
}
