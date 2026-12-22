import 'package:flutter_pecha/features/more/domain/entities/user_stats.dart';
import 'package:flutter_pecha/features/more/presentation/utils/practice_milestones.dart';
import 'package:flutter_test/flutter_test.dart';

UserStats _stats({int highest = 0, int mantras = 0, int timerMs = 0}) =>
    UserStats(
      streak: StreakStats(current: 0, highest: highest, week: const []),
      totalTimer: timerMs,
      totalAccumulated: mantras,
      totalPracticeDays: 0,
    );

void main() {
  const hour = Duration.millisecondsPerHour;

  test('shows the highest reached of each kind, then the nearest to come', () {
    final milestones = practiceMilestones(
      _stats(highest: 21, mantras: 78948, timerMs: 70 * hour + hour ~/ 4),
    );

    expect(
      [for (final m in milestones) (m.kind, m.target, m.isReached)],
      [
        (PracticeMilestoneKind.streak, 21, true),
        (PracticeMilestoneKind.mantras, 50000, true),
        (PracticeMilestoneKind.meditation, 50, true),
        // 79% of the way, against 70% to 100 hours and 43% to 49 days.
        (PracticeMilestoneKind.mantras, 100000, false),
      ],
    );
    expect(milestones.last.remaining, 21052);
  });

  test('with nothing done, there is one to go for', () {
    final milestones = practiceMilestones(_stats());

    expect(milestones, hasLength(1));
    expect(milestones.single.isReached, isFalse);
  });

  test('past the last of every kind, only reached ones are left', () {
    final milestones = practiceMilestones(
      _stats(highest: 5000, mantras: 20000000, timerMs: 20000 * hour),
    );

    expect(milestones, hasLength(3));
    expect(milestones.every((m) => m.isReached), isTrue);
  });
}
