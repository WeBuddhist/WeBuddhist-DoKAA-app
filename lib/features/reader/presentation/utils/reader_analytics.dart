import 'package:flutter_pecha/core/analytics/analytics_events.dart';
import 'package:flutter_pecha/core/analytics/analytics_providers.dart';
import 'package:flutter_pecha/core/analytics/analytics_service.dart';
import 'package:flutter_pecha/core/analytics/analytics_tracking.dart';
import 'package:flutter_pecha/core/network/connectivity_service.dart';
import 'package:flutter_pecha/features/reader/data/models/navigation_context.dart';
import 'package:flutter_pecha/features/reader/data/models/reader_state.dart';
import 'package:flutter_pecha/features/reader/data/models/reader_slot_config.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Where the reader was opened from, carried on `reader_opened` as `source`.
enum ReaderOpenSource {
  plan,
  routine,
  recitation,
  search,
  aiSearch,
  deepLink,
  collection,
  groupChant,
  library,
  bookmark;

  String get key => switch (this) {
    ReaderOpenSource.aiSearch => 'ai_search',
    ReaderOpenSource.deepLink => 'deep_link',
    ReaderOpenSource.groupChant => 'group_chant',
    _ => name,
  };
}

/// The tracking plan's source for a navigation source. Plain browsing has no
/// source of its own, so it counts as the library.
ReaderOpenSource readerOpenSourceFor(NavigationSource? source) {
  return switch (source) {
    NavigationSource.plan => ReaderOpenSource.plan,
    NavigationSource.routine => ReaderOpenSource.routine,
    NavigationSource.recitationList => ReaderOpenSource.recitation,
    NavigationSource.search => ReaderOpenSource.search,
    NavigationSource.deepLink => ReaderOpenSource.deepLink,
    NavigationSource.groupRecitationCollection ||
    NavigationSource.myRecitationCollection => ReaderOpenSource.collection,
    NavigationSource.groupAccumulatorChant => ReaderOpenSource.groupChant,
    NavigationSource.normal || null => ReaderOpenSource.library,
  };
}

/// How the text is laid out, carried on `reader_opened` as `layout`.
enum ReaderLayout { single, interlinear, split }

/// The layout the reader starts in: a translation underneath when the
/// parallel toggle is on, else one text. Split panels open later.
ReaderLayout readerLayoutFor(ReaderDualLayoutSettings settings) =>
    settings.secondaryEnabled ? ReaderLayout.interlinear : ReaderLayout.single;

/// A reader setting, carried as `setting` on `reader_setting_changed`.
enum ReaderSetting {
  originalSize,
  translationSize,
  spacing,
  verseNumbers,
  background,
  font,
  translation,
  original;

  String get key => switch (this) {
    ReaderSetting.originalSize => 'original_size',
    ReaderSetting.translationSize => 'translation_size',
    ReaderSetting.verseNumbers => 'verse_numbers',
    _ => name,
  };
}

/// A segment action bar button, carried on `reader_action_tapped`.
enum ReaderAction { copy, bookmark, share, commentary, version, video }

/// A verse sheet tab, carried as `panel` on `reader_resources_opened` and
/// `reader_resource_opened`. Named as the backend's reading activity names
/// them (WeBuddhist-Backend#1351).
String readerPanelKey(ReaderResourceTab tab) => switch (tab) {
  ReaderResourceTab.commentary => 'commentary',
  ReaderResourceTab.versions => 'translation',
  ReaderResourceTab.rootText => 'root_text',
  ReaderResourceTab.videos => 'videos',
};

/// What opened a verse sheet tab, carried as `trigger` on
/// `reader_resources_opened`.
enum ReaderPanelTrigger {
  /// The person tapped the tab.
  tap,

  /// The sheet opened its first tab with something, on its own.
  auto,

  /// A plan task asked for this tab.
  plan,

  /// The person tapped another verse while the tab was open.
  verseTapped;

  String get key => switch (this) {
    ReaderPanelTrigger.verseTapped => 'verse_tapped',
    _ => name,
  };
}

/// What one reading session added up to.
class ReaderSessionSummary {
  const ReaderSessionSummary({
    required this.duration,
    required this.pagesLoaded,
    required this.maxSegmentNumber,
    this.firstSegmentId,
    this.furthestSegmentId,
  });

  final Duration duration;
  final int pagesLoaded;
  final int maxSegmentNumber;

  /// The first verse on screen in this session, where reading started.
  final String? firstSegmentId;

  /// The furthest verse reached in the text, the one [maxSegmentNumber]
  /// counts to.
  final String? furthestSegmentId;
}

/// Counts one reading session: from the reader opening until it closes or
/// stays in the background past [backgroundGrace]. Time in the background is
/// not reading, so a session that ends there ends when it left the screen.
class ReaderSessionTracker {
  ReaderSessionTracker({DateTime Function()? now}) : _now = now ?? DateTime.now;

  static const Duration backgroundGrace = Duration(seconds: 30);

  final DateTime Function() _now;
  DateTime? _startedAt;
  DateTime? _backgroundedAt;
  int _pagesLoaded = 0;
  int _maxSegmentNumber = 0;
  String? _firstSegmentId;
  String? _furthestSegmentId;

  bool get isActive => _startedAt != null;

  /// How long the app has been in the background, zero while in front.
  Duration get backgroundedFor {
    final at = _backgroundedAt;
    return at == null ? Duration.zero : _now().difference(at);
  }

  /// Starts a session. The furthest segment carries over: a reader coming
  /// back after a long break is still that far into the text.
  void start() {
    _startedAt = _now();
    _backgroundedAt = null;
    _pagesLoaded = 0;
    _firstSegmentId = null;
  }

  void pageLoaded() => _pagesLoaded++;

  /// [segmentId] is kept with the furthest number, so the session can say
  /// which verse it was, not only how far.
  void segmentReached(int segmentNumber, {String? segmentId}) {
    if (segmentNumber > _maxSegmentNumber) {
      _maxSegmentNumber = segmentNumber;
      if (segmentId != null) _furthestSegmentId = segmentId;
    } else if (segmentNumber == _maxSegmentNumber && segmentId != null) {
      _furthestSegmentId ??= segmentId;
    }
  }

  /// The top verse on screen. The first one this session is where its
  /// reading started.
  void segmentSeen(String segmentId) {
    if (_startedAt == null) return;
    _firstSegmentId ??= segmentId;
  }

  void background() => _backgroundedAt ??= _now();

  void foreground() => _backgroundedAt = null;

  /// Ends the session, or returns null when none is running.
  ReaderSessionSummary? end() {
    final startedAt = _startedAt;
    if (startedAt == null) return null;
    final endedAt = _backgroundedAt ?? _now();
    _startedAt = null;
    _backgroundedAt = null;
    final firstSegmentId = _firstSegmentId;
    _firstSegmentId = null;
    return ReaderSessionSummary(
      duration: endedAt.difference(startedAt),
      pagesLoaded: _pagesLoaded,
      maxSegmentNumber: _maxSegmentNumber,
      firstSegmentId: firstSegmentId,
      furthestSegmentId: _furthestSegmentId,
    );
  }
}

/// Product analytics for the reader: one method per tracked event, so the
/// event names and their property keys live in one place. Every call fires
/// and forgets; callers fire after the thing happened, never optimistically.
class ReaderAnalytics {
  const ReaderAnalytics(
    this._analytics, {
    this.isOffline = _deviceOffline,
  });

  final AnalyticsService _analytics;

  /// Whether the phone has no internet now. Sent as `is_offline` on the
  /// reading events, so reading done without a connection (sent later from
  /// PostHog's queue) can be told apart.
  final bool Function() isOffline;

  static bool _deviceOffline() => !ConnectivityService.instance.isOnline;

  /// The reader showed its first page. Fired once per screen.
  void readerOpened({
    required String textId,
    required String textTitle,
    required ReaderOpenSource source,
    required String language,
    required String versionId,
    required ReaderLayout layout,
    String? script,
    String? entrySegment,
  }) {
    _analytics.trackInBackground(AnalyticsEvents.readerOpened, {
      AnalyticsProperties.textId: textId,
      AnalyticsProperties.textTitle: textTitle,
      AnalyticsProperties.source: source.key,
      AnalyticsProperties.language: language,
      AnalyticsProperties.versionId: versionId,
      AnalyticsProperties.script: script,
      AnalyticsProperties.layout: layout.name,
      AnalyticsProperties.entrySegment: entrySegment,
      AnalyticsProperties.isOffline: isOffline(),
    });
  }

  /// A page fetch returned. [pageNumber] counts fetches for this text.
  void readerPageLoaded({
    required String textId,
    required int pageNumber,
    required int segmentCount,
    required int loadMs,
  }) {
    _analytics.trackInBackground(AnalyticsEvents.readerPageLoaded, {
      AnalyticsProperties.textId: textId,
      AnalyticsProperties.pageNumber: pageNumber,
      AnalyticsProperties.segmentCount: segmentCount,
      AnalyticsProperties.loadMs: loadMs,
    });
  }

  /// The reader closed or sat in the background too long. How far into the
  /// text the reader got is only sent when the text's length is known.
  void readerSessionEnded({
    required String textId,
    required ReaderSessionSummary session,
    int? segmentsTotal,
  }) {
    final hasTotal = segmentsTotal != null && segmentsTotal > 0;
    _analytics.trackInBackground(AnalyticsEvents.readerSessionEnded, {
      AnalyticsProperties.textId: textId,
      AnalyticsProperties.durationSeconds: session.duration.inSeconds,
      AnalyticsProperties.pagesLoaded: session.pagesLoaded,
      AnalyticsProperties.maxSegmentNumber: session.maxSegmentNumber,
      AnalyticsProperties.firstSegmentId: session.firstSegmentId,
      AnalyticsProperties.furthestSegmentId: session.furthestSegmentId,
      AnalyticsProperties.isOffline: isOffline(),
      if (hasTotal) AnalyticsProperties.segmentsTotal: segmentsTotal,
      if (hasTotal)
        AnalyticsProperties.pctReached: (session.maxSegmentNumber *
                100 /
                segmentsTotal)
            .round()
            .clamp(0, 100),
    });
  }

  /// A reader setting the user changed. [value] is left out when it has no
  /// simple form (a font choice).
  void settingChanged({required ReaderSetting setting, Object? value}) {
    _analytics.trackInBackground(AnalyticsEvents.readerSettingChanged, {
      AnalyticsProperties.setting: setting.key,
      if (value != null) AnalyticsProperties.value: value,
    });
  }

  /// One live-recitation visit, sent when its socket closes: how long the
  /// reader followed the operator, and how often following paused and
  /// resumed.
  void recitationLiveFollowed({
    required String eventId,
    required Duration following,
    required int pausedCount,
    required int resumedCount,
  }) {
    _analytics.trackInBackground(AnalyticsEvents.recitationLiveFollowed, {
      AnalyticsProperties.eventId: eventId,
      AnalyticsProperties.followingS: following.inSeconds,
      AnalyticsProperties.pausedCount: pausedCount,
      AnalyticsProperties.resumedCount: resumedCount,
    });
  }

  void actionTapped({required ReaderAction action, required String textId}) {
    _analytics.trackInBackground(AnalyticsEvents.readerActionTapped, {
      AnalyticsProperties.action: action.name,
      AnalyticsProperties.textId: textId,
    });
  }

  /// A verse's sheet showed [tab]: what the person looked at next to a
  /// verse, whether they tapped the tab or the sheet opened it for them.
  void resourcesOpened({
    required String textId,
    required String segmentId,
    required ReaderResourceTab tab,
    required ReaderPanelTrigger trigger,
  }) {
    _analytics.trackInBackground(AnalyticsEvents.readerResourcesOpened, {
      AnalyticsProperties.textId: textId,
      AnalyticsProperties.segmentId: segmentId,
      AnalyticsProperties.panel: readerPanelKey(tab),
      AnalyticsProperties.trigger: trigger.key,
      AnalyticsProperties.isOffline: isOffline(),
    });
  }

  /// One item in a verse sheet tab was opened to read in full: a
  /// commentary, a translation or the root text, by its text or edition id.
  void resourceOpened({
    required String textId,
    required String segmentId,
    required ReaderResourceTab tab,
    required String? resourceId,
    required String resourceLanguage,
  }) {
    _analytics.trackInBackground(AnalyticsEvents.readerResourceOpened, {
      AnalyticsProperties.textId: textId,
      AnalyticsProperties.segmentId: segmentId,
      AnalyticsProperties.panel: readerPanelKey(tab),
      AnalyticsProperties.resourceId: resourceId,
      AnalyticsProperties.resourceLanguage: resourceLanguage,
      AnalyticsProperties.isOffline: isOffline(),
    });
  }
}

final readerAnalyticsProvider = Provider<ReaderAnalytics>((ref) {
  return ReaderAnalytics(ref.watch(analyticsServiceProvider));
});
