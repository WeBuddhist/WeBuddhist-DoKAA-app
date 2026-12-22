import 'package:equatable/equatable.dart';

/// One day the streak counts, with what was practiced on it. All four amounts
/// are 0 when the app was opened and nothing was counted.
class PracticeDay extends Equatable {
  const PracticeDay({
    required this.date,
    this.timerMs = 0,
    this.accumulated = 0,
    this.recitationsCompleted = 0,
    this.planDaysCompleted = 0,
  });

  /// The user's local day, at midnight.
  final DateTime date;
  final int timerMs;
  final int accumulated;
  final int recitationsCompleted;
  final int planDaysCompleted;

  @override
  List<Object?> get props => [
    date,
    timerMs,
    accumulated,
    recitationsCompleted,
    planDaysCompleted,
  ];
}

/// The streak's days of one calendar year, oldest first.
class PracticeDays extends Equatable {
  const PracticeDays({required this.days});

  static const empty = PracticeDays(days: []);

  final List<PracticeDay> days;

  /// The days of the month [month] falls in.
  List<PracticeDay> ofMonth(DateTime month) => [
    for (final day in days)
      if (day.date.year == month.year && day.date.month == month.month) day,
  ];

  bool contains(DateTime date) => days.any((day) => day.date == date);

  @override
  List<Object?> get props => [days];
}
