// Links, pushes and routine notifications into a feature that's off open
// Home; into a feature that's on, they go where they went before.
import 'package:flutter/material.dart';
import 'package:flutter_pecha/core/brand/brand.dart';
import 'package:flutter_pecha/core/deep_linking/deep_link_router.dart';
import 'package:flutter_pecha/features/notifications/data/services/notification_service.dart';
import 'package:flutter_pecha/features/push_notifications/presentation/push_message_navigator.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

/// Every location resolves to a page that prints it, so a test can read
/// where a link went.
GoRouter _router() => GoRouter(
  initialLocation: '/start',
  routes: [
    GoRoute(path: '/start', builder: (_, __) => const Text('start')),
    GoRoute(
      path: '/:a',
      builder: (_, state) => Text('at:${state.uri.path}'),
      routes: [
        GoRoute(
          path: ':b',
          builder: (_, state) => Text('at:${state.uri.path}'),
          routes: [
            GoRoute(
              path: ':c',
              builder: (_, state) => Text('at:${state.uri.path}'),
              routes: [
                GoRoute(
                  path: ':d',
                  builder: (_, state) => Text('at:${state.uri.path}'),
                ),
              ],
            ),
          ],
        ),
      ],
    ),
  ],
);

bool Function(BrandFeature) _allBut(BrandFeature off) =>
    (feature) => feature != off;

void main() {
  const links = {
    'https://webuddhist.com/open/series/s1': BrandFeature.plans,
    'https://webuddhist.com/open/plan/p1': BrandFeature.plans,
    'https://webuddhist.com/open/reader/t1': BrandFeature.reader,
    'https://webuddhist.com/open/group/g1': BrandFeature.spaces,
    'https://webuddhist.com/open/events/e1': BrandFeature.spaces,
    'https://webuddhist.com/open/group-accumulator/a1?group=g1':
        BrandFeature.spaces,
    'https://webuddhist.com/open/reels/r1': BrandFeature.learn,
    'https://webuddhist.com/open/mala/m1': BrandFeature.mala,
    'https://webuddhist.com/open/timer/t1': BrandFeature.timer,
    'https://webuddhist.com/open/poem/p1': BrandFeature.poems,
    'webuddhist://practice': BrandFeature.practice,
  };

  group('deep links', () {
    for (final MapEntry(key: link, value: feature) in links.entries) {
      testWidgets('$link opens Home with ${feature.name} off', (tester) async {
        final router = _router();
        await tester.pumpWidget(MaterialApp.router(routerConfig: router));
        final routed = DeepLinkRouter.route(
          Uri.parse(link),
          router,
          source: 'test',
          isEnabled: _allBut(feature),
        );
        await tester.pumpAndSettle();
        expect(routed, isTrue);
        expect(find.text('at:/home'), findsOneWidget);
      });

      testWidgets('$link selects the Home tab with ${feature.name} off', (
        tester,
      ) async {
        final router = _router();
        await tester.pumpWidget(MaterialApp.router(routerConfig: router));
        final tabs = <int>[];
        DeepLinkRouter.route(
          Uri.parse(link),
          router,
          source: 'test',
          tabSetter: tabs.add,
          isEnabled: _allBut(feature),
        );
        await tester.pumpAndSettle();
        expect(tabs, [0]);
      });

      testWidgets('$link leaves Home with ${feature.name} on', (tester) async {
        final router = _router();
        await tester.pumpWidget(MaterialApp.router(routerConfig: router));
        DeepLinkRouter.route(
          Uri.parse(link),
          router,
          source: 'test',
          baseLocation: '/home',
          // A plan link without a navigator falls back to its location.
          isEnabled: (_) => true,
        );
        await tester.pumpAndSettle();
        expect(find.text('start'), findsNothing);
        expect(
          find.byWidgetPredicate(
            (w) =>
                w is Text && w.data!.startsWith('at:/') && w.data != 'at:/home',
          ),
          link.contains('/reels/')
              ? findsNothing // a reel lands on Home, then opens in Learn
              : findsOneWidget,
        );
      });
    }
  });

  group('push taps', () {
    const targets = {
      PushTapTarget.practice: BrandFeature.practice,
      PushTapTarget.practiceMyPractices: BrandFeature.practice,
      PushTapTarget.seriesDetail: BrandFeature.plans,
      PushTapTarget.timers: BrandFeature.timer,
      PushTapTarget.groupChat: BrandFeature.chat,
      PushTapTarget.directChat: BrandFeature.chat,
      PushTapTarget.postDetail: BrandFeature.connect,
      PushTapTarget.eventDetail: BrandFeature.spaces,
      PushTapTarget.groupProfile: BrandFeature.spaces,
    };
    for (final MapEntry(key: target, value: feature) in targets.entries) {
      test('${target.name} opens Home with ${feature.name} off', () {
        final resolution = PushTapResolution(target, sourceId: 'x');
        expect(
          brandPushTapTarget(resolution, isEnabled: _allBut(feature)),
          PushTapTarget.home,
        );
        expect(brandPushTapTarget(resolution, isEnabled: (_) => true), target);
      });
    }

    test('a prayer push opens its page without the sheet', () {
      const off = BrandFeature.prayerRequests;
      expect(
        brandPushTapTarget(
          const PushTapResolution(
            PushTapTarget.eventPrayerRequests,
            sourceId: 'e1',
          ),
          isEnabled: _allBut(off),
        ),
        PushTapTarget.eventDetail,
      );
      expect(
        brandPushTapTarget(
          const PushTapResolution(
            PushTapTarget.groupPrayerRequests,
            sourceId: 'g1',
          ),
          isEnabled: _allBut(off),
        ),
        PushTapTarget.groupProfile,
      );
    });

    test('a prayer push known only by its room opens Home', () {
      expect(
        brandPushTapTarget(
          const PushTapResolution(
            PushTapTarget.eventPrayerRequests,
            sourceId: 'room',
            resolvesRoom: true,
          ),
          isEnabled: _allBut(BrandFeature.prayerRequests),
        ),
        PushTapTarget.home,
      );
    });

    test('a chat message push follows Chat, a prayer push prayer requests', () {
      final chat = resolvePushTap({
        'session_type': 'CHAT',
        'chat_kind': 'GROUP',
        'notification_type': 'CHAT_MESSAGE',
        'group_id': 'g1',
        'source_id': 'room',
      });
      final prayer = resolvePushTap({
        'session_type': 'CHAT',
        'chat_kind': 'GROUP',
        'notification_type': 'PRAYER_REQUEST',
        'group_id': 'g1',
        'source_id': 'room',
      });
      expect(pushTapFeature(chat.target), BrandFeature.chat);
      expect(pushTapFeature(prayer.target), BrandFeature.prayerRequests);
    });
  });

  test('routine notifications open My Practices only with Practice on', () {
    expect(routineNotificationOpensPractice(isEnabled: (_) => true), isTrue);
    expect(
      routineNotificationOpensPractice(
        isEnabled: _allBut(BrandFeature.practice),
      ),
      isFalse,
    );
  });
}
