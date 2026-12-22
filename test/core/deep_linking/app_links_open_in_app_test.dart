import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_pecha/core/deep_linking/app_links_deep_link_service.dart';
import 'package:flutter_pecha/features/reader/data/models/navigation_context.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

GoRouter _buildTestRouter() {
  return GoRouter(
    initialLocation: '/home',
    routes: [
      GoRoute(
        path: '/home',
        builder: (_, __) => const Text('home'),
        routes: [
          GoRoute(
            path: 'events/:eventId',
            builder: (_, state) =>
                Text('event:${state.pathParameters['eventId']}'),
          ),
        ],
      ),
    ],
  );
}

void main() {
  group('AppLinksDeepLinkService.openKept', () {
    testWidgets('opens a kept link where it leads, and does not keep it again', (
      tester,
    ) async {
      NavigationContext? read;
      final router = GoRouter(
        initialLocation: '/home',
        routes: [
          GoRoute(path: '/home', builder: (_, __) => const Text('home')),
          GoRoute(
            path: '/reader/:textId',
            builder: (_, state) {
              read = state.extra as NavigationContext?;
              return const Text('reader');
            },
          ),
        ],
      );
      await tester.pumpWidget(MaterialApp.router(routerConfig: router));
      final plans = <(String, int?, String?)>[];
      final reels = <String>[];
      final service =
          AppLinksDeepLinkService.instance
            ..setRouter(router)
            ..setOnboardingGate((_, {required opensOnlyHome}) => true)
            ..setPlanNavigator((id, day, language) {
              plans.add((id, day, language));
            })
            ..setReelOpener(reels.add);
      addTearDown(
        () => service.setOnboardingGate((_, {required opensOnlyHome}) => false),
      );
      Uri open(String path) => Uri.parse('https://webuddhist.com/open/$path');

      service.openKept(open('plan/p1/day/3?lang=bo'));
      expect(plans, [('p1', 3, 'bo')]);

      service.openKept(open('reels/r1'));
      await tester.pumpAndSettle();
      expect(reels, ['r1']);

      service.openKept(open('reader/t1?segment=s9'));
      await tester.pumpAndSettle();
      expect(find.text('reader'), findsOneWidget);
      expect(read?.targetSegmentId, 's9');
    });
  });

  group('AppLinksDeepLinkService.openInApp', () {
    testWidgets('routes a first-party link tapped inside the app', (
      tester,
    ) async {
      final router = _buildTestRouter();
      await tester.pumpWidget(MaterialApp.router(routerConfig: router));
      final service = AppLinksDeepLinkService.instance..setRouter(router);

      final uri = Uri.parse('https://webuddhist.com/open/events/ev-1');
      expect(service.openInApp(uri), isTrue);
      await tester.pumpAndSettle();
      expect(find.text('event:ev-1'), findsOneWidget);

      // Unlike OS-delivered links, a second tap on the same link is not
      // swallowed by the duplicate-dispatch window.
      router.pop();
      await tester.pumpAndSettle();
      expect(service.openInApp(uri), isTrue);
      await tester.pumpAndSettle();
      expect(find.text('event:ev-1'), findsOneWidget);
    });

    testWidgets('plan links use the in-app opener, not the OS reset path', (
      tester,
    ) async {
      final router = _buildTestRouter();
      await tester.pumpWidget(MaterialApp.router(routerConfig: router));
      // Not awaited: push() completes only when the route is popped.
      unawaited(router.push('/home/events/ev-9'));
      await tester.pumpAndSettle();

      var osNavigatorCalls = 0;
      String? inAppPlanId;
      int? inAppDay;
      final service =
          AppLinksDeepLinkService.instance
            ..setRouter(router)
            ..setPlanNavigator((_, __, ___) => osNavigatorCalls++)
            ..setInAppPlanNavigator((planId, dayNumber, _) {
              inAppPlanId = planId;
              inAppDay = dayNumber;
            });

      final routed = service.openInApp(
        Uri.parse('https://webuddhist.com/open/plan/plan-2/day/3'),
      );
      await tester.pumpAndSettle();

      expect(routed, isTrue);
      expect(inAppPlanId, 'plan-2');
      expect(inAppDay, 3);
      expect(osNavigatorCalls, 0);
      // The screen the link was tapped from is still there underneath.
      expect(find.text('event:ev-9'), findsOneWidget);
    });

    testWidgets('leaves third-party and shortener links to the browser', (
      tester,
    ) async {
      final router = _buildTestRouter();
      await tester.pumpWidget(MaterialApp.router(routerConfig: router));
      final service = AppLinksDeepLinkService.instance..setRouter(router);

      expect(service.openInApp(Uri.parse('https://pech.as/abc123')), isFalse);
      expect(
        service.openInApp(Uri.parse('https://example.com/open/x')),
        isFalse,
      );
      await tester.pumpAndSettle();
      expect(find.text('home'), findsOneWidget);
    });
  });
}
