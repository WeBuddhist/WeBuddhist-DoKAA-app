import 'package:flutter_pecha/features/more/domain/entities/practice_day.dart';

class PracticeDaysModel {
  const PracticeDaysModel({required this.days});

  final List<PracticeDayModel> days;

  factory PracticeDaysModel.fromJson(Map<String, dynamic> json) {
    final days = json['days'] as List<dynamic>? ?? const [];
    return PracticeDaysModel(
      days:
          days
              .whereType<Map<String, dynamic>>()
              .map(PracticeDayModel.fromJson)
              .toList(),
    );
  }

  PracticeDays toEntity() =>
      PracticeDays(days: [for (final day in days) day.toEntity()]);
}

class PracticeDayModel {
  const PracticeDayModel({
    required this.date,
    required this.timerMs,
    required this.accumulated,
    required this.recitationsCompleted,
    required this.planDaysCompleted,
  });

  final DateTime date;
  final int timerMs;
  final int accumulated;
  final int recitationsCompleted;
  final int planDaysCompleted;

  factory PracticeDayModel.fromJson(Map<String, dynamic> json) {
    int count(String key) => (json[key] as num?)?.toInt() ?? 0;

    return PracticeDayModel(
      // `YYYY-MM-DD` parses as local midnight, which is what the day is.
      date: DateTime.parse(json['date'] as String),
      timerMs: count('timer_ms'),
      accumulated: count('accumulated'),
      recitationsCompleted: count('recitations_completed'),
      planDaysCompleted: count('plan_days_completed'),
    );
  }

  PracticeDay toEntity() => PracticeDay(
    date: date,
    timerMs: timerMs,
    accumulated: accumulated,
    recitationsCompleted: recitationsCompleted,
    planDaysCompleted: planDaysCompleted,
  );
}
