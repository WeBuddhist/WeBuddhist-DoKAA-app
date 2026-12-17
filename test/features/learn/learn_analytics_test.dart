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
        'tab_switch',
      ]);
      expect(LearnExit.values.map((e) => e.key), [
        'left',
        'app_background',
        'covered',
        'tab_switched',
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
        'trigger': 'tap',
      });
    });

    test('a switch made by a reel\'s link says so', () {
      analytics.tabSwitched(
        from: ReelFeedTab.following,
        to: ReelFeedTab.forYou,
        trigger: LearnSwitchTrigger.deepLink,
      );

      expect(service.events.single.properties, {
        'from': 'learn_following',
        'to': 'learn_for_you',
        'trigger': 'deep_link',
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
      // Covered by another page: its reel ('z') is another screen's, so it
      // is ignored; this feed's own reel ('a') is the one it comes back to.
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
      expect(service.events[3].properties['items_started'], 1);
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

  group('LearnFeedSession, reels on screen before a visit opens', () {
    late LearnFeedSession session;

    setUp(() => session = LearnFeedSession(analytics));

    test('the first reel, started while the screen builds, is counted', () {
      // The carousel sends its start before the visit opens after the frame.
      session.onReelEvent('a', ReelEventType.viewStarted);
      session.open(LearnSurface.spaceReels, LearnEntry.profileGrid);
      session.onReelEvent('a', ReelEventType.engagedView);
      session.close(LearnExit.left);

      expect(service.events.last.properties['items_started'], 1);
      expect(service.events.last.properties['items_engaged'], 1);
    });

    test('a reel still showing when the app comes back is counted again', () {
      session.open(LearnSurface.forYou, LearnEntry.tab);
      session.onReelEvent('a', ReelEventType.viewStarted);
      session.onReelEvent('a', ReelEventType.engagedView);
      session.close(LearnExit.appBackground);
      // Back in front: the same reel sends no new start.
      session.open(LearnSurface.forYou, LearnEntry.resume);
      session.close(LearnExit.left);

      expect(service.events.last.properties['items_started'], 1);
      expect(service.events.last.properties['items_engaged'], 1);
    });

    test('switching the feed ends its visit and starts the other\'s', () {
      session.open(LearnSurface.forYou, LearnEntry.tab);
      session.onReelEvent('a', ReelEventType.viewStarted);
      session.switchSurface(LearnSurface.following);
      // The same feed again changes nothing.
      session.switchSurface(LearnSurface.following);
      session.onReelEvent('b', ReelEventType.viewStarted);
      session.close(LearnExit.left);

      final visits = [
        for (final e in service.events)
          if (e.name == AnalyticsEvents.learnFeedClosed) e.properties,
      ];
      expect(visits.map((p) => (p['surface'], p['reason'])), [
        ('learn_for_you', 'tab_switched'),
        ('learn_following', 'left'),
      ]);
      // Each feed counts only its own reel.
      expect(visits.map((p) => p['items_started']), [1, 1]);
      final opened = [
        for (final e in service.events)
          if (e.name == AnalyticsEvents.learnFeedOpened) e.properties['entry'],
      ];
      expect(opened, ['tab', 'tab_switch']);
    });

    test('a switch keeps the old reel\'s late engagement in the old feed', () {
      session.open(LearnSurface.forYou, LearnEntry.tab);
      session.onReelEvent('a', ReelEventType.viewStarted);
      session.beginSwitch();
      // In the switch frame: the new feed's reel starts, then the old one
      // ends and reports its engagement (a carousel's first slide, 3 s).
      session.onReelEvent('b', ReelEventType.viewStarted);
      session.onReelEvent('a', ReelEventType.engagedView);
      session.completeSwitch(LearnSurface.following);
      session.close(LearnExit.left);

      final visits = [
        for (final e in service.events)
          if (e.name == AnalyticsEvents.learnFeedClosed) e.properties,
      ];
      expect(
        visits.map(
          (p) => (p['surface'], p['items_started'], p['items_engaged']),
        ),
        [('learn_for_you', 1, 1), ('learn_following', 1, 0)],
      );
    });

    test('a switch made by a reel\'s link opens the new visit as a link', () {
      session.open(LearnSurface.following, LearnEntry.tab);
      session.onReelEvent('a', ReelEventType.viewStarted);
      session.beginSwitch();
      session.onReelEvent('shared', ReelEventType.viewStarted);
      session.completeSwitch(LearnSurface.forYou, entry: LearnEntry.deepLink);
      session.close(LearnExit.left);

      final opened = [
        for (final e in service.events)
          if (e.name == AnalyticsEvents.learnFeedOpened)
            (e.properties['surface'], e.properties['entry']),
      ];
      expect(opened, [
        ('learn_following', 'tab'),
        ('learn_for_you', 'deep_link'),
      ]);
      final closed = [
        for (final e in service.events)
          if (e.name == AnalyticsEvents.learnFeedClosed)
            (e.properties['surface'], e.properties['items_started']),
      ];
      expect(closed, [('learn_following', 1), ('learn_for_you', 1)]);
    });

    test('an empty new feed does not get the old reel', () {
      session.open(LearnSurface.forYou, LearnEntry.tab);
      session.onReelEvent('a', ReelEventType.viewStarted);
      session.beginSwitch();
      session.onReelEvent('a', ReelEventType.engagedView);
      session.completeSwitch(LearnSurface.following);
      session.close(LearnExit.left);

      expect(service.events.last.properties['items_started'], 0);
      expect(service.events.last.properties['items_engaged'], 0);
    });

    test('a covered screen ignores the reels of the page over it', () {
      session.open(LearnSurface.forYou, LearnEntry.tab);
      session.onReelEvent('a', ReelEventType.viewStarted);
      session.close(LearnExit.covered);
      // A space's reels, opened over this feed, play on the shared queue.
      session.onReelEvent('s1', ReelEventType.viewStarted);
      session.onReelEvent('s1', ReelEventType.engagedView);
      // Back: this feed's own reel, paused meanwhile, is still on screen.
      session.open(LearnSurface.forYou, LearnEntry.resume);
      session.close(LearnExit.left);

      expect(service.events.last.properties['items_started'], 1);
      expect(service.events.last.properties['items_engaged'], 0);
    });

    test('engagement counts only for a reel the visit saw start', () {
      session.open(LearnSurface.forYou, LearnEntry.tab);
      session.onReelEvent('x', ReelEventType.engagedView);
      session.close(LearnExit.left);

      expect(service.events.last.properties['items_engaged'], 0);
    });

    test('switching with no visit open does nothing', () {
      session.switchSurface(LearnSurface.following);
      expect(service.events, isEmpty);
    });

    test('a new reel resets what counts as engaged', () {
      session.onReelEvent('a', ReelEventType.viewStarted);
      session.onReelEvent('a', ReelEventType.engagedView);
      session.onReelEvent('b', ReelEventType.viewStarted);
      session.open(LearnSurface.forYou, LearnEntry.tab);
      session.close(LearnExit.left);

      expect(service.events.last.properties['items_started'], 1);
      expect(service.events.last.properties['items_engaged'], 0);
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

  testWidgets('a listener that throws does not stop the batch or the others', (
    tester,
  ) async {
    final batches = <int>[];
    final queue = ReelEventsQueue((events) async => batches.add(events.length));
    var heard = 0;

    queue.addListener((_, _) => throw StateError('listener failed'));
    queue.addListener((_, _) => heard++);
    for (var i = 0; i < ReelEventsQueue.maxBatch; i++) {
      queue.add('r$i', ReelEventType.viewStarted);
    }

    expect(batches, [ReelEventsQueue.maxBatch]);
    expect(heard, ReelEventsQueue.maxBatch);
    queue.dispose();
  });
}
