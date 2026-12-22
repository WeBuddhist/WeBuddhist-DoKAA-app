import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_pecha/core/analytics/analytics_events.dart';
import 'package:flutter_pecha/core/analytics/analytics_providers.dart';
import 'package:flutter_pecha/core/analytics/analytics_service.dart';
import 'package:flutter_pecha/core/analytics/analytics_tracking.dart';
import 'package:flutter_pecha/features/mala/domain/entities/accumulator_group.dart';
import 'package:flutter_pecha/features/mala/domain/entities/mala_accumulation_selection.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Which accumulation the beads count into, carried as `mode`.
enum MalaMode { personal, group }

/// How the beads were advanced during a session, carried as `input`.
enum MalaInput { tap, swipe, mixed }

/// What switched the mantra, carried on `mala_mantra_switched` as `via`.
enum MalaSwitchVia { carousel, catalogue }

/// Where the Mala screen was opened from, carried on `mala_screen_opened` as
/// `source`. Openers put it in the `/mala` route's extra under `'source'`.
enum MalaOpenSource {
  home,
  practiceTab,
  me,
  routine,
  notification,
  bookmarks,
  groupAccumulation,
  deepLink;

  String get key => switch (this) {
    MalaOpenSource.practiceTab => 'practice_tab',
    MalaOpenSource.groupAccumulation => 'group_accumulation',
    MalaOpenSource.deepLink => 'deep_link',
    _ => name,
  };
}

extension MalaSelectionAnalytics on MalaAccumulationSelection {
  MalaMode get analyticsMode => isPersonal ? MalaMode.personal : MalaMode.group;
}

/// The group's own id for a selected group accumulation, so `group_id` joins
/// with the group chat and event analytics. Null until the joined groups have
/// loaded, or when [groupAccumulatorId] is not among them.
String? malaGroupIdFor(
  List<AccumulatorGroup> groups,
  String? groupAccumulatorId,
) {
  if (groupAccumulatorId == null) return null;
  for (final group in groups) {
    if (group.groupAccumulatorId == groupAccumulatorId) return group.groupId;
  }
  return null;
}

/// Product analytics for the mala: one method per tracked action, so the
/// event names and their property keys live in one place. Every call fires
/// and forgets; callers fire after the count or change really happened, never
/// per bead tap and never optimistically.
class MalaAnalytics {
  const MalaAnalytics(this._analytics);

  final AnalyticsService _analytics;

  /// Once per screen open, after the persisted selection has loaded so
  /// [mode] is the one the user will count into.
  ///
  /// A space mantra has no preset: [presetId] is null and
  /// [groupAccumulatorId] / [mantraId] say what was opened instead.
  void screenOpened({
    required String? presetId,
    String? groupAccumulatorId,
    String? mantraId,
    required String mantraName,
    required MalaMode mode,
    String? groupId,
    MalaOpenSource? source,
  }) {
    _analytics.trackInBackground(AnalyticsEvents.malaScreenOpened, {
      if (presetId != null) AnalyticsProperties.presetId: presetId,
      if (groupAccumulatorId != null)
        AnalyticsProperties.groupAccumulatorId: groupAccumulatorId,
      if (mantraId != null) AnalyticsProperties.mantraId: mantraId,
      AnalyticsProperties.mantraName: mantraName,
      AnalyticsProperties.mode: mode.name,
      if (groupId != null) AnalyticsProperties.groupId: groupId,
      if (source != null) AnalyticsProperties.source: source.key,
    });
  }

  /// [startingTotal] is the accumulation's total before the first bead.
  void sessionStarted({
    required String? presetId,
    String? groupAccumulatorId,
    String? mantraId,
    required MalaMode mode,
    String? groupId,
    required int startingTotal,
  }) {
    _analytics.trackInBackground(AnalyticsEvents.malaSessionStarted, {
      if (presetId != null) AnalyticsProperties.presetId: presetId,
      if (groupAccumulatorId != null)
        AnalyticsProperties.groupAccumulatorId: groupAccumulatorId,
      if (mantraId != null) AnalyticsProperties.mantraId: mantraId,
      AnalyticsProperties.mode: mode.name,
      if (groupId != null) AnalyticsProperties.groupId: groupId,
      AnalyticsProperties.startingTotal: startingTotal,
    });
  }

  /// [rounds] counts rounds in this session; [secondsSinceLastRound] is null
  /// for the first round of a session.
  void roundCompleted({
    required String? presetId,
    String? groupAccumulatorId,
    String? mantraId,
    required String mantraName,
    required int rounds,
    required MalaMode mode,
    String? groupId,
    int? secondsSinceLastRound,
  }) {
    _analytics.trackInBackground(AnalyticsEvents.malaRoundCompleted, {
      if (presetId != null) AnalyticsProperties.presetId: presetId,
      if (groupAccumulatorId != null)
        AnalyticsProperties.groupAccumulatorId: groupAccumulatorId,
      if (mantraId != null) AnalyticsProperties.mantraId: mantraId,
      AnalyticsProperties.mantraName: mantraName,
      AnalyticsProperties.rounds: rounds,
      AnalyticsProperties.mode: mode.name,
      if (groupId != null) AnalyticsProperties.groupId: groupId,
      if (secondsSinceLastRound != null)
        AnalyticsProperties.secondsSinceLastRound: secondsSinceLastRound,
    });
  }

  /// [durationSeconds] runs from the first counted bead to the last.
  void sessionEnded({
    required String? presetId,
    String? groupAccumulatorId,
    String? mantraId,
    required MalaMode mode,
    String? groupId,
    required int durationSeconds,
    required int beadsCounted,
    required int roundsCompleted,
    required MalaInput input,
  }) {
    _analytics.trackInBackground(AnalyticsEvents.malaSessionEnded, {
      if (presetId != null) AnalyticsProperties.presetId: presetId,
      if (groupAccumulatorId != null)
        AnalyticsProperties.groupAccumulatorId: groupAccumulatorId,
      if (mantraId != null) AnalyticsProperties.mantraId: mantraId,
      AnalyticsProperties.mode: mode.name,
      if (groupId != null) AnalyticsProperties.groupId: groupId,
      AnalyticsProperties.durationSeconds: durationSeconds,
      AnalyticsProperties.beadsCounted: beadsCounted,
      AnalyticsProperties.roundsCompleted: roundsCompleted,
      AnalyticsProperties.input: input.name,
    });
  }

  void mantraSwitched({
    required String fromPresetId,
    required String toPresetId,
    required MalaSwitchVia via,
  }) {
    _analytics.trackInBackground(AnalyticsEvents.malaMantraSwitched, {
      AnalyticsProperties.fromPresetId: fromPresetId,
      AnalyticsProperties.toPresetId: toPresetId,
      AnalyticsProperties.via: via.name,
    });
  }

  /// [groupId] is the group entered, or the one left when going personal.
  void modeChanged({
    required MalaMode from,
    required MalaMode to,
    String? groupId,
  }) {
    _analytics.trackInBackground(AnalyticsEvents.malaModeChanged, {
      AnalyticsProperties.from: from.name,
      AnalyticsProperties.to: to.name,
      if (groupId != null) AnalyticsProperties.groupId: groupId,
    });
  }

  /// The "add rounds" dialog was confirmed and the rounds were counted.
  void offlineRoundsAdded({required String presetId, required int rounds}) {
    _analytics.trackInBackground(AnalyticsEvents.malaOfflineRoundsAdded, {
      AnalyticsProperties.presetId: presetId,
      AnalyticsProperties.rounds: rounds,
    });
  }

  /// [reason] is the sync trigger that failed; [pendingDelta] the beads still
  /// unsynced afterwards.
  void syncFailed({required String reason, required int pendingDelta}) {
    _analytics.trackInBackground(AnalyticsEvents.malaSyncFailed, {
      AnalyticsProperties.reason: reason,
      AnalyticsProperties.pendingDelta: pendingDelta,
    });
  }

  /// A mala setting the user changed. The image and skin fire after the
  /// server saved them and carry the mantra; a null [value] there means the
  /// default was restored.
  void settingChanged({
    required MalaSetting setting,
    Object? value,
    String? presetId,
  }) {
    _analytics.trackInBackground(AnalyticsEvents.malaSettingChanged, {
      AnalyticsProperties.setting: setting.key,
      AnalyticsProperties.value:
          value ?? (setting.isAppearance ? 'default' : null),
      if (presetId != null) AnalyticsProperties.presetId: presetId,
    });
  }

  /// The count was reset to zero on the server. [groupAccumulatorId] is set
  /// when a group accumulation's count was reset.
  void countReset({required String presetId, String? groupAccumulatorId}) {
    _analytics.trackInBackground(AnalyticsEvents.malaCountReset, {
      AnalyticsProperties.presetId: presetId,
      AnalyticsProperties.mode:
          groupAccumulatorId == null ? 'personal' : 'group',
      if (groupAccumulatorId != null)
        AnalyticsProperties.groupAccumulatorId: groupAccumulatorId,
    });
  }
}

/// A mala setting, carried as `setting` on `mala_setting_changed`.
enum MalaSetting {
  sound,
  vibration,
  leftHanded,
  animation,
  speed,
  deityImage,
  skin;

  String get key => switch (this) {
    MalaSetting.leftHanded => 'left_handed',
    MalaSetting.deityImage => 'deity_image',
    _ => name,
  };

  bool get isAppearance =>
      this == MalaSetting.deityImage || this == MalaSetting.skin;
}

/// Reports `mala_mantra_switched` once the person settles on a mantra, so the
/// mantras they only swipe past on the way are never counted.
///
/// Settling is counting a bead or adding rounds on the mantra ([settle]), or
/// staying on it for [settleAfter] while the screen is visible. The wait stops while the app is
/// in the background or another page covers the screen ([setCovered]), and
/// starts again from zero when the screen is back. The switch runs from the
/// mantra they last settled on to the one they settle on now, so swiping away
/// and back is no switch, and neither is leaving the screen before settling.
/// Only preset-to-preset switches are reported: a space mantra has no preset
/// of its own, so pass null for it.
class MalaSwitchTracker with WidgetsBindingObserver {
  MalaSwitchTracker(
    this._analytics, {
    this.settleAfter = const Duration(seconds: 2),
  });

  final MalaAnalytics _analytics;
  final Duration settleAfter;

  /// The mantra the person last settled on; null for a space mantra.
  String? _settledPresetId;

  /// The mantra on screen now; null for a space mantra.
  String? _shownPresetId;
  bool _moved = false;

  /// The carousel moved and the person has not settled yet.
  bool _pending = false;
  bool _covered = false;
  bool _inBackground = false;
  bool _disposed = false;
  Timer? _timer;

  /// Follows the app going to the background and back.
  void start() => WidgetsBinding.instance.addObserver(this);

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.paused:
      case AppLifecycleState.hidden:
      case AppLifecycleState.detached:
        _inBackground = true;
      case AppLifecycleState.resumed:
        _inBackground = false;
      case AppLifecycleState.inactive:
        return;
    }
    _restartTimer();
  }

  /// Another page is over the screen (true) or has closed (false).
  void setCovered(bool covered) {
    _covered = covered;
    _restartTimer();
  }

  /// Waits [settleAfter] from now, but only while the screen is visible.
  void _restartTimer() {
    _timer?.cancel();
    _timer = null;
    if (_disposed || !_pending || _covered || _inBackground) return;
    _timer = Timer(settleAfter, settle);
  }

  /// The carousel moved from one mantra to another.
  void moved({required String? fromPresetId, required String? toPresetId}) {
    if (!_moved) {
      // The mantra the screen opened on counts as settled.
      _moved = true;
      _settledPresetId = fromPresetId;
    }
    _shownPresetId = toPresetId;
    _pending = true;
    _restartTimer();
  }

  /// The person settled on the mantra on screen. Safe to call on every bead.
  void settle() {
    _timer?.cancel();
    _timer = null;
    if (!_moved) return;
    _pending = false;
    final from = _settledPresetId;
    final to = _shownPresetId;
    _settledPresetId = to;
    if (from == null || to == null || from == to) return;
    _analytics.mantraSwitched(
      fromPresetId: from,
      toPresetId: to,
      via: MalaSwitchVia.carousel,
    );
  }

  /// Drops a switch that has not settled yet.
  void dispose() {
    _disposed = true;
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    _timer = null;
  }
}

/// Groups counted beads into sessions for `mala_session_started`,
/// `mala_round_completed` and `mala_session_ended`.
///
/// A session starts on the first counted bead and ends when the screen closes
/// ([dispose]), the app leaves the foreground, no bead lands for
/// [idleTimeout], or the next bead belongs to another mantra or accumulation.
/// Its duration runs from the first bead to the last, so idle time is never
/// counted as practice.
class MalaSessionTracker with WidgetsBindingObserver {
  MalaSessionTracker(
    this._analytics, {
    DateTime Function()? clock,
    this.idleTimeout = const Duration(minutes: 5),
  }) : _clock = clock ?? DateTime.now;

  final MalaAnalytics _analytics;
  final DateTime Function() _clock;
  final Duration idleTimeout;

  _MalaSession? _session;
  Timer? _idle;

  void start() => WidgetsBinding.instance.addObserver(this);

  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    end();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached ||
        state == AppLifecycleState.hidden) {
      end();
    }
  }

  /// One counted bead; [total] is the accumulation's total after it landed.
  /// A space mantra passes a null [presetId] with its [groupAccumulatorId]
  /// and [mantraId], so its sessions are never counted as a preset's.
  void onBead({
    required String? presetId,
    String? groupAccumulatorId,
    String? mantraId,
    required String mantraName,
    required MalaMode mode,
    required String? groupId,
    required int total,
    required bool roundComplete,
    required MalaInput input,
  }) {
    final now = _clock();
    var session = _session;
    if (session != null &&
        !session.matches(presetId, groupAccumulatorId, mode, groupId)) {
      end();
      session = null;
    }
    if (session == null) {
      session = _MalaSession(
        presetId: presetId,
        groupAccumulatorId: groupAccumulatorId,
        mantraId: mantraId,
        mode: mode,
        groupId: groupId,
        startedAt: now,
        input: input,
      );
      _session = session;
      _analytics.sessionStarted(
        presetId: presetId,
        groupAccumulatorId: groupAccumulatorId,
        mantraId: mantraId,
        mode: mode,
        groupId: groupId,
        startingTotal: total - 1,
      );
    }
    session.beads++;
    session.lastBeadAt = now;
    if (session.input != input) session.input = MalaInput.mixed;
    if (roundComplete) {
      final last = session.lastRoundAt;
      session.rounds++;
      session.lastRoundAt = now;
      _analytics.roundCompleted(
        presetId: presetId,
        groupAccumulatorId: groupAccumulatorId,
        mantraId: mantraId,
        mantraName: mantraName,
        rounds: session.rounds,
        mode: mode,
        groupId: groupId,
        secondsSinceLastRound:
            last == null ? null : now.difference(last).inSeconds,
      );
    }
    _idle?.cancel();
    _idle = Timer(idleTimeout, end);
  }

  /// Ends the open session, if any. Safe to call repeatedly.
  void end() {
    _idle?.cancel();
    _idle = null;
    final session = _session;
    if (session == null) return;
    _session = null;
    _analytics.sessionEnded(
      presetId: session.presetId,
      groupAccumulatorId: session.groupAccumulatorId,
      mantraId: session.mantraId,
      mode: session.mode,
      groupId: session.groupId,
      durationSeconds:
          session.lastBeadAt.difference(session.startedAt).inSeconds,
      beadsCounted: session.beads,
      roundsCompleted: session.rounds,
      input: session.input,
    );
  }
}

class _MalaSession {
  _MalaSession({
    required this.presetId,
    this.groupAccumulatorId,
    this.mantraId,
    required this.mode,
    required this.groupId,
    required this.startedAt,
    required this.input,
  }) : lastBeadAt = startedAt;

  final String? presetId;
  final String? groupAccumulatorId;
  final String? mantraId;
  final MalaMode mode;
  final String? groupId;
  final DateTime startedAt;
  DateTime lastBeadAt;
  DateTime? lastRoundAt;
  MalaInput input;
  int beads = 0;
  int rounds = 0;

  bool matches(
    String? presetId,
    String? groupAccumulatorId,
    MalaMode mode,
    String? groupId,
  ) =>
      this.presetId == presetId &&
      this.groupAccumulatorId == groupAccumulatorId &&
      this.mode == mode &&
      this.groupId == groupId;
}

final malaAnalyticsProvider = Provider<MalaAnalytics>((ref) {
  return MalaAnalytics(ref.watch(analyticsServiceProvider));
});
