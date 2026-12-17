import 'package:flutter_pecha/core/analytics/analytics_events.dart';
import 'package:flutter_pecha/core/analytics/analytics_providers.dart';
import 'package:flutter_pecha/core/analytics/analytics_service.dart';
import 'package:flutter_pecha/core/analytics/analytics_tracking.dart';
import 'package:flutter_pecha/features/learn/domain/entities/reel.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Which feed a Learn event happened in, carried as `surface`. Named as
/// WeBuddhist-app#1344 names them, so PostHog and the backend's events split
/// the same way.
enum LearnSurface {
  forYou,
  following,

  /// A space's own reels, opened from its profile's Learn grid.
  spaceReels;

  String get key => switch (this) {
    LearnSurface.forYou => 'learn_for_you',
    LearnSurface.following => 'learn_following',
    LearnSurface.spaceReels => 'space_reels',
  };

  static LearnSurface ofTab(ReelFeedTab tab) => switch (tab) {
    ReelFeedTab.forYou => LearnSurface.forYou,
    ReelFeedTab.following => LearnSurface.following,
  };
}

/// How a Learn visit began, carried as `entry` on `learn_feed_opened`.
enum LearnEntry {
  /// The Learn tab was opened from the bottom navigation.
  tab,

  /// A shared reel's link (`/open/reels/{id}`) opened it.
  deepLink,

  /// A space's Learn grid opened its reels.
  profileGrid,

  /// The app came back to the front, or a page or sheet over the feed
  /// closed, with Learn still showing.
  resume,

  /// Following <-> For you: each feed is its own visit.
  tabSwitch;

  String get key => switch (this) {
    LearnEntry.deepLink => 'deep_link',
    LearnEntry.profileGrid => 'profile_grid',
    LearnEntry.tabSwitch => 'tab_switch',
    _ => name,
  };
}

/// Why a Learn visit ended, carried as `reason` on `learn_feed_closed`.
enum LearnExit {
  /// Left the Learn tab, or went back from a space's reels.
  left,

  /// The app went to the background.
  appBackground,

  /// A page or the sign-in sheet opened over the feed.
  covered,

  /// Switched to the other feed, which starts a visit of its own.
  tabSwitched;

  String get key => switch (this) {
    LearnExit.appBackground => 'app_background',
    LearnExit.tabSwitched => 'tab_switched',
    _ => name,
  };
}

/// What changed the feed, carried as `trigger` on `learn_tab_switched`.
enum LearnSwitchTrigger {
  /// The person tapped For you or Following.
  tap,

  /// A shared reel's link opened For you (WeBuddhist-app#1396).
  deepLink;

  String get key => switch (this) {
    LearnSwitchTrigger.deepLink => 'deep_link',
    _ => name,
  };
}

/// How a like was given, carried as `method` on `reel_liked`.
enum ReelLikeMethod {
  button,
  doubleTap;

  String get key => switch (this) {
    ReelLikeMethod.doubleTap => 'double_tap',
    _ => name,
  };
}

/// PostHog for the Learn feed: the mirrored subset WeBuddhist-app#1344 asks
/// for (sessions, likes, saves; shares go through `content_shared` and joins
/// through `group_followed`). Each reel view and watch time goes to the
/// backend only, through [ReelEventsQueue]. Every call fires and forgets,
/// after the thing happened.
class LearnAnalytics {
  const LearnAnalytics(this._analytics);

  final AnalyticsService _analytics;

  void feedOpened({required LearnSurface surface, required LearnEntry entry}) {
    _analytics.trackInBackground(AnalyticsEvents.learnFeedOpened, {
      AnalyticsProperties.surface: surface.key,
      AnalyticsProperties.entry: entry.key,
    });
  }

  void feedClosed({
    required LearnSurface surface,
    required LearnExit reason,
    required Duration duration,
    required int itemsStarted,
    required int itemsEngaged,
  }) {
    _analytics.trackInBackground(AnalyticsEvents.learnFeedClosed, {
      AnalyticsProperties.surface: surface.key,
      AnalyticsProperties.reason: reason.key,
      AnalyticsProperties.durationSeconds: duration.inSeconds,
      AnalyticsProperties.itemsStarted: itemsStarted,
      AnalyticsProperties.itemsEngaged: itemsEngaged,
    });
  }

  /// Following ↔ For you, by a tap on the tabs or a reel's link.
  void tabSwitched({
    required ReelFeedTab from,
    required ReelFeedTab to,
    LearnSwitchTrigger trigger = LearnSwitchTrigger.tap,
  }) {
    if (from == to) return;
    _analytics.trackInBackground(AnalyticsEvents.learnTabSwitched, {
      AnalyticsProperties.from: LearnSurface.ofTab(from).key,
      AnalyticsProperties.to: LearnSurface.ofTab(to).key,
      AnalyticsProperties.trigger: trigger.key,
    });
  }

  /// The server took the like or unlike.
  void liked(
    Reel reel, {
    required bool liked,
    required LearnSurface surface,
    ReelLikeMethod method = ReelLikeMethod.button,
  }) {
    _analytics.trackInBackground(
      liked ? AnalyticsEvents.reelLiked : AnalyticsEvents.reelUnliked,
      {
        ..._reel(reel, surface),
        if (liked) AnalyticsProperties.method: method.key,
      },
    );
  }

  /// The server took the save or unsave.
  void saved(Reel reel, {required bool saved, required LearnSurface surface}) {
    _analytics.trackInBackground(
      saved ? AnalyticsEvents.reelSaved : AnalyticsEvents.reelUnsaved,
      _reel(reel, surface),
    );
  }

  static Map<String, Object?> _reel(Reel reel, LearnSurface surface) => {
    AnalyticsProperties.reelId: reel.id,
    AnalyticsProperties.groupId: reel.space.id,
    AnalyticsProperties.contentType: reel.type.name,
    AnalyticsProperties.surface: surface.key,
  };
}

final learnAnalyticsProvider = Provider<LearnAnalytics>((ref) {
  return LearnAnalytics(ref.watch(analyticsServiceProvider));
});

/// How the next Learn visit began, when something other than the tab opened
/// it (a reel's link sets [LearnEntry.deepLink]). Read once, then cleared.
final learnEntryProvider = StateProvider<LearnEntry?>((ref) => null);

/// One Learn visit: from the feed showing until it stops showing. Counts the
/// reels started and engaged with (3 s, or a carousel's second slide), as the
/// backend's view events say, for `learn_feed_closed`.
class LearnFeedSession {
  LearnFeedSession(this._analytics, {DateTime Function()? now})
    : _now = now ?? DateTime.now;

  final LearnAnalytics _analytics;
  final DateTime Function() _now;

  LearnSurface? _surface;
  DateTime? _startedAt;
  final _started = <String>{};
  final _engaged = <String>{};

  /// The reel on screen, kept while no visit is open too: its
  /// `viewStarted` can come before the visit opens (the first reel starts
  /// while the screen builds; the visit opens after the frame), and a reel
  /// still showing when the app comes back sends no new one.
  String? _current;
  bool _currentEngaged = false;

  /// Covered by another page. Every Learn screen hears the one shared event
  /// queue, so what plays now is another screen's (a space's reels opened
  /// over this feed); this screen's own reel is paused. Ignored until the
  /// next visit opens, so it is never taken for this screen's reel.
  bool _covered = false;

  /// Between [beginSwitch] and [completeSwitch]: the old feed's reel is
  /// still ending while the new feed's first reel starts.
  bool _switching = false;
  final _pendingStarted = <String>{};
  final _pendingEngaged = <String>{};

  bool get isOpen => _startedAt != null;

  /// Starts a visit; does nothing while one is open.
  void open(LearnSurface surface, LearnEntry entry) {
    if (isOpen) return;
    _covered = false;
    _surface = surface;
    _startedAt = _now();
    _started.clear();
    _engaged.clear();
    // The reel already on screen is part of this visit.
    final current = _current;
    if (current != null) {
      _started.add(current);
      if (_currentEngaged) _engaged.add(current);
    }
    _analytics.feedOpened(surface: surface, entry: entry);
  }

  /// A view event the feed sent to the backend; counts each reel once.
  void onReelEvent(String reelId, ReelEventType type) {
    if (_covered) return;
    if (type == ReelEventType.viewStarted) {
      _current = reelId;
      _currentEngaged = false;
    } else if (type == ReelEventType.engagedView && reelId == _current) {
      _currentEngaged = true;
    }
    if (!isOpen) return;
    switch (type) {
      case ReelEventType.viewStarted:
        // During a switch a new start is the new feed's.
        (_switching ? _pendingStarted : _started).add(reelId);
      case ReelEventType.engagedView:
        // Engaged only counts for a reel this visit saw start, so a late
        // event from a reel that was never this visit's is not counted.
        if (_started.contains(reelId)) {
          _engaged.add(reelId);
        } else if (_pendingStarted.contains(reelId)) {
          _pendingEngaged.add(reelId);
        }
      case ReelEventType.watchTime:
      case ReelEventType.completed:
      case ReelEventType.fullTeachingTap:
        break;
    }
  }

  /// The other feed was picked. The old feed's reel ends only as its
  /// widget goes, after this frame, and may report its engagement then; so
  /// this visit stays open until [completeSwitch], after the frame, and a
  /// new start meanwhile is kept for the new feed's visit.
  void beginSwitch() {
    if (!isOpen || _switching) return;
    _switching = true;
    _current = null;
    _currentEngaged = false;
    _pendingStarted.clear();
    _pendingEngaged.clear();
  }

  /// Ends the old feed's visit, with all its reel's events, and opens the
  /// new feed's, with the reels that started there since [beginSwitch].
  /// [entry] is [LearnEntry.deepLink] when a reel's link made the switch.
  void completeSwitch(
    LearnSurface surface, {
    LearnEntry entry = LearnEntry.tabSwitch,
  }) {
    if (!_switching) return;
    final started = {..._pendingStarted};
    final engaged = {..._pendingEngaged};
    close(LearnExit.tabSwitched);
    open(surface, entry);
    _started.addAll(started);
    _engaged.addAll(engaged);
  }

  /// [beginSwitch] and [completeSwitch] at once. Does nothing with no visit
  /// open (the next one opens on the new feed) or on the same feed.
  void switchSurface(LearnSurface surface) {
    if (!isOpen || surface == _surface) return;
    beginSwitch();
    completeSwitch(surface);
  }

  /// Ends the visit; does nothing when none is open.
  void close(LearnExit reason) {
    final startedAt = _startedAt;
    final surface = _surface;
    if (startedAt == null || surface == null) return;
    _startedAt = null;
    _switching = false;
    _pendingStarted.clear();
    _pendingEngaged.clear();
    if (reason == LearnExit.covered) _covered = true;
    _analytics.feedClosed(
      surface: surface,
      reason: reason,
      duration: _now().difference(startedAt),
      itemsStarted: _started.length,
      itemsEngaged: _engaged.length,
    );
  }
}
