import 'package:flutter_pecha/core/analytics/analytics_events.dart';
import 'package:flutter_pecha/core/analytics/share_analytics.dart';
import 'package:flutter_pecha/features/group_profile/presentation/utils/group_analytics.dart';
import 'package:flutter_pecha/features/learn/domain/entities/reel.dart';
import 'package:flutter_pecha/features/learn/presentation/providers/reel_events.dart';
import 'package:flutter_pecha/features/learn/presentation/utils/learn_analytics.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../core/analytics/recording_analytics_service.dart';

const _reel = Reel(
  id: 'r1',
  type: ReelType.carousel,
  space: ReelSpace(id: 's1', name: 'S'),
  caption: '',
  language: 'EN',
  images: [ReelImage(url: 'https://x/1.webp')],
  counts: ReelCounts(),
  viewer: ReelViewer(),
);

void main() {
  late RecordingAnalyticsService service;
  late LearnAnalytics analytics;

  setUp(() {
    service = RecordingAnalyticsService();
    analytics = LearnAnalytics(service);
  });

  group('LearnAnalytics', () {
    test('surfaces and entries are named as the card names them', () {
      expect(LearnSurface.values.map((s) => s.key), [
        'learn_for_you',
        'learn_following',
        'space_reels',
      ]);
      expect(LearnEntry.values.map((e) => e.key), [
        'tab',
        'deep_link',
        'profile_grid',
        'resume',
      ]);
      expect(LearnExit.values.map((e) => e.key), [
        'left',
        'app_background',
        'covered',
      ]);
      expect(ShareSurface.reel.key, 'reel');
    });

    test('a like names the reel, its space, its kind and how it was given', () {
      analytics.liked(
        _reel,
        liked: true,
        surface: LearnSurface.following,
        method: ReelLikeMethod.doubleTap,
      );
      analytics.liked(_reel, liked: false, surface: LearnSurface.forYou);

      expect(service.eventNames, [
        AnalyticsEvents.reelLiked,
        AnalyticsEvents.reelUnliked,
      ]);
      expect(service.events.first.properties, {
        'reel_id': 'r1',
        'group_id': 's1',
        'content_type': 'carousel',
        'surface': 'learn_following',
        'method': 'double_tap',
      });
      // An unlike has no method.
      expect(service.events.last.properties, {
        'reel_id': 'r1',
        'group_id': 's1',
        'content_type': 'carousel',
        'surface': 'learn_for_you',
      });
    });

    test('a save and an unsave', () {
      analytics.saved(_reel, saved: true, surface: LearnSurface.spaceReels);
      analytics.saved(_reel, saved: false, surface: LearnSurface.spaceReels);

      expect(service.eventNames, [
        AnalyticsEvents.reelSaved,
        AnalyticsEvents.reelUnsaved,
      ]);
      expect(service.events.first.properties['surface'], 'space_reels');
    });

    test('a tab switch, but not a tap on the tab already shown', () {
      analytics.tabSwitched(
        from: ReelFeedTab.forYou,
        to: ReelFeedTab.following,
      );
      analytics.tabSwitched(from: ReelFeedTab.forYou, to: ReelFeedTab.forYou);

      expect(service.eventNames, [AnalyticsEvents.learnTabSwitched]);
      expect(service.events.single.properties, {
        'from': 'learn_for_you',
        'to': 'learn_following',
      });
    });
  });

  group('LearnFeedSession', () {
    late DateTime now;
    late LearnFeedSession session;

    setUp(() {
      now = DateTime(2026, 12, 16, 10);
      session = LearnFeedSession(analytics, now: () => now);
    });

    test('counts each reel started and engaged once, and the time', () {
      session.open(LearnSurface.forYou, LearnEntry.deepLink);
      session.onReelEvent('a', ReelEventType.viewStarted);
      session.onReelEvent('a', ReelEventType.engagedView);
      session.onReelEvent('a', ReelEventType.watchTime);
      session.onReelEvent('b', ReelEventType.viewStarted);
      // Back to the first reel: still one reel.
      session.onReelEvent('a', ReelEventType.viewStarted);
      now = now.add(const Duration(seconds: 95));
      session.close(LearnExit.appBackground);

      expect(service.eventNames, [
        AnalyticsEvents.learnFeedOpened,
        AnalyticsEvents.learnFeedClosed,
      ]);
      expect(service.events.first.properties, {
        'surface': 'learn_for_you',
        'entry': 'deep_link',
      });
      expect(service.events.last.properties, {
        'surface': 'learn_for_you',
        'reason': 'app_background',
        'duration_s': 95,
        'items_started': 2,
        'items_engaged': 1,
      });
    });

    test('opens and closes once, and a new visit starts its counts afresh', () {
      session.open(LearnSurface.following, LearnEntry.tab);
      session.open(LearnSurface.forYou, LearnEntry.tab);
      session.onReelEvent('a', ReelEventType.viewStarted);
      session.close(LearnExit.covered);
      session.close(LearnExit.left);
      // Between visits nothing is counted.
      session.onReelEvent('z', ReelEventType.viewStarted);

      session.open(LearnSurface.following, LearnEntry.resume);
      session.close(LearnExit.left);

      expect(service.eventNames, [
        AnalyticsEvents.learnFeedOpened,
        AnalyticsEvents.learnFeedClosed,
        AnalyticsEvents.learnFeedOpened,
        AnalyticsEvents.learnFeedClosed,
      ]);
      expect(service.events[1].properties['surface'], 'learn_following');
      expect(service.events[1].properties['items_started'], 1);
      expect(service.events[3].properties['items_started'], 0);
      expect(service.events[2].properties['entry'], 'resume');
    });
  });

  test('a join from Learn is a group_followed via learn, with no type', () {
    GroupAnalytics(service).groupFollowed(
      groupId: 's1',
      groupType: null,
      via: GroupViewSource.learn,
    );

    expect(service.events.single.name, AnalyticsEvents.groupFollowed);
    expect(service.events.single.properties, {
      'group_id': 's1',
      'via': 'learn',
    });
  });

  testWidgets('the event queue tells its listeners of each event', (
    tester,
  ) async {
    final queue = ReelEventsQueue((_) async {});
    final heard = <(String, ReelEventType)>[];
    void listener(String id, ReelEventType type) => heard.add((id, type));

    queue.addListener(listener);
    queue.add('a', ReelEventType.viewStarted);
    queue.add('a', ReelEventType.engagedView);
    queue.removeListener(listener);
    queue.add('b', ReelEventType.viewStarted);

    expect(heard, [
      ('a', ReelEventType.viewStarted),
      ('a', ReelEventType.engagedView),
    ]);
    // Stops its 10 s timer inside the test: the test checks for leftover
    // timers before any teardown runs.
    queue.dispose();
  });
}
