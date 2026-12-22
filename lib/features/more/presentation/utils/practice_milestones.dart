import 'package:flutter_pecha/features/more/domain/entities/user_stats.dart';

enum PracticeMilestoneKind { streak, mantras, meditation }

/// A round number to practice towards. For [PracticeMilestoneKind.meditation]
/// [target] is in hours and [remaining] in milliseconds; the others count
/// days and mantras.
class PracticeMilestone {
  const PracticeMilestone({
    required this.kind,
    required this.target,
    required this.remaining,
    required this.progress,
  });

  final PracticeMilestoneKind kind;
  final int target;
  final int remaining;

  /// How much of [target] is done, from 0 to 1.
  final double progress;

  bool get isReached => remaining <= 0;
}

const _streakDays = [3, 7, 21, 49, 108, 365, 1000];
const _mantras = [108, 1000, 10000, 50000, 100000, 500000, 1000000, 10000000];
const _meditationHours = [1, 10, 50, 100, 500, 1000, 10000];

/// The highest milestone reached of each kind, then the nearest one to come.
List<PracticeMilestone> practiceMilestones(UserStats stats) {
  final tracks = [
    _track(PracticeMilestoneKind.streak, stats.streak.highest, _streakDays),
    _track(PracticeMilestoneKind.mantras, stats.totalAccumulated, _mantras),
    _track(
      PracticeMilestoneKind.meditation,
      stats.totalTimer,
      _meditationHours,
      unit: Duration.millisecondsPerHour,
    ),
  ];
  final toCome = [
    for (final track in tracks) ...track.where((m) => !m.isReached).take(1),
  ]..sort((a, b) => b.progress.compareTo(a.progress));

  return [
    for (final track in tracks)
      if (track.any((m) => m.isReached)) track.lastWhere((m) => m.isReached),
    ...toCome.take(1),
  ];
}

List<PracticeMilestone> _track(
  PracticeMilestoneKind kind,
  int done,
  List<int> targets, {
  int unit = 1,
}) => [
  for (final target in targets)
    PracticeMilestone(
      kind: kind,
      target: target,
      remaining: target * unit - done,
      progress: (done / (target * unit)).clamp(0, 1).toDouble(),
    ),
];
