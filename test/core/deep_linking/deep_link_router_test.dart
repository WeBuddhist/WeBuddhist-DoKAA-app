import 'package:flutter/material.dart';
import 'package:flutter_pecha/core/deep_linking/deep_link_router.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

/// Stub router mirroring the app's `/home` -> group -> group-accumulator
/// route shape, so back-stack behavior can be asserted without the real app.
GoRouter _buildTestRouter() {
  return GoRouter(
    initialLocation: '/home',
    routes: [
      GoRoute(
        path: '/home',
        builder: (_, __) => const Text('home'),
        routes: [
          GoRoute(
            path: 'group/:groupId',
            builder: (_, state) =>
                Text('group:${state.pathParameters['groupId']}'),
            routes: [
              GoRoute(
                path: 'recitation-collections/:collectionId',
                builder: (_, __) => const Text('collection'),
              ),
            ],
          ),
          GoRoute(
            path: 'group-accumulator/:accumulatorId',
            builder: (_, state) => Text(
              'accumulator:${state.pathParameters['accumulatorId']}',
            ),
          ),
          GoRoute(
            path: 'events/:eventId',
            builder: (_, state) =>
                Text('event:${state.pathParameters['eventId']}'),
          ),
          GoRoute(
            path: 'poems',
            builder: (_, state) {
              final extra = state.extra as Map<String, dynamic>?;
              final poemId =
                  extra?['initialPoemId'] as String? ??
                  state.uri.queryParameters['poemId'];
              return Text('poems:${poemId ?? ''}');
            },
          ),
        ],
      ),
    ],
  );
}

void main() {
  group('DeepLinkRouter group accumulator links', () {
    testWidgets(
      'pushes group page beneath accumulator so back unwinds '
      'accumulator -> group -> root, and selects the Connect tab',
      (tester) async {
        final router = _buildTestRouter();
        int? selectedTab;
        await tester.pumpWidget(MaterialApp.router(routerConfig: router));

        final routed = DeepLinkRouter.route(
          Uri.parse(
            'https://webuddhist.com/open/group-accumulator/acc-1?group=grp-1',
          ),
          router,
          source: 'test',
          baseLocation: '/home',
          tabSetter: (index) => selectedTab = index,
        );
        await tester.pumpAndSettle();

        expect(routed, isTrue);
        expect(find.text('accumulator:acc-1'), findsOneWidget);
        // MainTab.connect.index == 2
        expect(selectedTab, 2);

        router.pop();
        await tester.pumpAndSettle();
        expect(find.text('group:grp-1'), findsOneWidget);
        expect(
          router.state.uri.queryParameters['from'],
          'deep_link_parent',
        );

        router.pop();
        await tester.pumpAndSettle();
        expect(find.text('home'), findsOneWidget);
      },
    );

    testWidgets(
      'opens accumulator directly on root when the group param is missing',
      (tester) async {
        final router = _buildTestRouter();
        await tester.pumpWidget(MaterialApp.router(routerConfig: router));

        final routed = DeepLinkRouter.route(
          Uri.parse('https://webuddhist.com/open/group-accumulator/acc-2'),
          router,
          source: 'test',
          baseLocation: '/home',
        );
        await tester.pumpAndSettle();

        expect(routed, isTrue);
        expect(find.text('accumulator:acc-2'), findsOneWidget);

        router.pop();
        await tester.pumpAndSettle();
        expect(find.text('home'), findsOneWidget);
      },
    );

    testWidgets('the space beneath a collection link is its parent', (
      tester,
    ) async {
      final router = _buildTestRouter();
      await tester.pumpWidget(MaterialApp.router(routerConfig: router));

      DeepLinkRouter.route(
        Uri.parse(
          'https://webuddhist.com/open/group/grp-1/recitation-collections/c1',
        ),
        router,
        source: 'test',
        baseLocation: '/home',
      );
      await tester.pumpAndSettle();
      expect(find.text('collection'), findsOneWidget);

      router.pop();
      await tester.pumpAndSettle();
      expect(find.text('group:grp-1'), findsOneWidget);
      expect(router.state.uri.queryParameters['from'], 'deep_link_parent');
    });

    testWidgets('existing group link still opens the group page', (
      tester,
    ) async {
      final router = _buildTestRouter();
      await tester.pumpWidget(MaterialApp.router(routerConfig: router));

      final routed = DeepLinkRouter.route(
        Uri.parse('https://webuddhist.com/open/group/grp-9'),
        router,
        source: 'test',
        baseLocation: '/home',
      );
      await tester.pumpAndSettle();

      expect(routed, isTrue);
      expect(find.text('group:grp-9'), findsOneWidget);
      expect(router.state.uri.queryParameters['from'], 'deep_link');

      router.pop();
      await tester.pumpAndSettle();
      expect(find.text('home'), findsOneWidget);
    });

    // The group post composer's in-app content picker posts these two
    // shapes (plus the accumulator, collection and reader ones above), so a
    // tapped post link must resolve for them.
    testWidgets('event link pushes the event on top of the current screen', (
      tester,
    ) async {
      final router = _buildTestRouter();
      await tester.pumpWidget(MaterialApp.router(routerConfig: router));

      final routed = DeepLinkRouter.route(
        Uri.parse('https://webuddhist.com/open/events/ev-3'),
        router,
        source: 'test',
      );
      await tester.pumpAndSettle();

      expect(routed, isTrue);
      expect(find.text('event:ev-3'), findsOneWidget);

      router.pop();
      await tester.pumpAndSettle();
      expect(find.text('home'), findsOneWidget);
    });

    // An Airbridge tracking link (the website's live event button) carries
    // this scheme link as its deep link.
    testWidgets('webuddhist://events link opens the event on top', (
      tester,
    ) async {
      final router = _buildTestRouter();
      await tester.pumpWidget(MaterialApp.router(routerConfig: router));

      final routed = DeepLinkRouter.route(
        Uri.parse('webuddhist://events/ev-4?airbridge_referrer=x'),
        router,
        source: 'airbridge',
      );
      await tester.pumpAndSettle();

      expect(routed, isTrue);
      expect(find.text('event:ev-4'), findsOneWidget);
      expect(router.state.uri.queryParameters['from'], 'deep_link');

      router.pop();
      await tester.pumpAndSettle();
      expect(find.text('home'), findsOneWidget);
    });

    // A space's landing page link opened signed out (#1274): the event page
    // has to be the route itself for the route guard to keep it.
    testWidgets('openAsBase opens the event as the location, not on top', (
      tester,
    ) async {
      final router = _buildTestRouter();
      await tester.pumpWidget(MaterialApp.router(routerConfig: router));
      router.push('/home/group/g1');
      await tester.pumpAndSettle();

      final routed = DeepLinkRouter.route(
        Uri.parse('webuddhist://events/ev-5?space=s1&lang=bo'),
        router,
        source: 'airbridge',
        openAsBase: true,
      );
      await tester.pumpAndSettle();

      expect(routed, isTrue);
      expect(find.text('event:ev-5'), findsOneWidget);
      expect(
        router.routerDelegate.currentConfiguration.uri.path,
        '/home/events/ev-5',
      );

      router.pop();
      await tester.pumpAndSettle();
      expect(find.text('home'), findsOneWidget);
    });

    // The website sends a download from a space through an Airbridge link
    // carrying this, so the first open after the install shows the space.
    testWidgets('webuddhist://group link opens the space on top', (
      tester,
    ) async {
      final router = _buildTestRouter();
      await tester.pumpWidget(MaterialApp.router(routerConfig: router));

      final routed = DeepLinkRouter.route(
        Uri.parse('webuddhist://group/grp-7?airbridge_referrer=x'),
        router,
        source: 'airbridge',
      );
      await tester.pumpAndSettle();

      expect(routed, isTrue);
      expect(find.text('group:grp-7'), findsOneWidget);
      expect(router.state.uri.queryParameters['from'], 'deep_link');

      router.pop();
      await tester.pumpAndSettle();
      expect(find.text('home'), findsOneWidget);
    });

    testWidgets('webuddhist://events link without an id opens home', (
      tester,
    ) async {
      final router = _buildTestRouter();
      await tester.pumpWidget(MaterialApp.router(routerConfig: router));

      final routed = DeepLinkRouter.route(
        Uri.parse('webuddhist://events'),
        router,
        source: 'airbridge',
      );
      await tester.pumpAndSettle();

      expect(routed, isTrue);
      expect(find.text('home'), findsOneWidget);
    });

    testWidgets('plan link hands the plan id to the plan navigator', (
      tester,
    ) async {
      final router = _buildTestRouter();
      await tester.pumpWidget(MaterialApp.router(routerConfig: router));
      String? openedPlanId;
      int? openedDay;

      final routed = DeepLinkRouter.route(
        Uri.parse('https://webuddhist.com/open/plan/plan-5'),
        router,
        source: 'test',
        planNavigator: (planId, dayNumber, _) {
          openedPlanId = planId;
          openedDay = dayNumber;
        },
      );
      await tester.pumpAndSettle();

      expect(routed, isTrue);
      expect(openedPlanId, 'plan-5');
      expect(openedDay, isNull);
      // Nothing was pushed: the navigator owns the plan screen.
      expect(find.text('home'), findsOneWidget);
    });

    testWidgets('poem link opens poems viewer on the shared poem', (
      tester,
    ) async {
      final router = _buildTestRouter();
      await tester.pumpWidget(MaterialApp.router(routerConfig: router));

      final routed = DeepLinkRouter.route(
        Uri.parse('https://webuddhist.com/open/poem/poem-7'),
        router,
        source: 'test',
        baseLocation: '/home',
      );
      await tester.pumpAndSettle();

      expect(routed, isTrue);
      expect(find.text('poems:poem-7'), findsOneWidget);

      router.pop();
      await tester.pumpAndSettle();
      expect(find.text('home'), findsOneWidget);
    });
  });

  group('DeepLinkRouter reel links', () {
    testWidgets('opens Home, then hands the reel to the opener', (
      tester,
    ) async {
      final router = _buildTestRouter();
      String? opened;
      int? selectedTab;
      await tester.pumpWidget(MaterialApp.router(routerConfig: router));

      final routed = DeepLinkRouter.route(
        Uri.parse('https://webuddhist.com/open/reels/reel-9'),
        router,
        source: 'test',
        baseLocation: '/home',
        tabSetter: (index) => selectedTab = index,
        reelOpener: (reelId) => opened = reelId,
      );
      await tester.pumpAndSettle();

      expect(routed, isTrue);
      expect(find.text('home'), findsOneWidget);
      expect(opened, 'reel-9');
      // The opener picks the tab: with Learn off, the link must stay on Home.
      expect(selectedTab, isNull);
    });

    testWidgets('without an opener it only opens Home', (tester) async {
      final router = _buildTestRouter();
      await tester.pumpWidget(MaterialApp.router(routerConfig: router));

      final routed = DeepLinkRouter.route(
        Uri.parse('https://webuddhist.com/open/reels/reel-9'),
        router,
        source: 'test',
      );
      await tester.pumpAndSettle();

      expect(routed, isTrue);
      expect(find.text('home'), findsOneWidget);
    });
  });
}
