import 'dart:convert';

import 'package:flutter_pecha/features/calendar/domain/models/calendar_event.dart';
import 'package:flutter_pecha/features/calendar/domain/tibetan_calendar_service.dart';

/// Text by language code (`en`, `hi`, `bo`). English is required; a language
/// the Department hasn't supplied yet shows the English text.
class DokaaText {
  const DokaaText(this._byLanguage);

  factory DokaaText.fromJson(Map<String, dynamic> json) {
    if ((json['en'] as String? ?? '').isEmpty) {
      throw FormatException('Festival text needs English', json);
    }
    return DokaaText(json.cast<String, String>());
  }

  final Map<String, String> _byLanguage;

  String resolve(String languageCode) =>
      _byLanguage[languageCode] ?? _byLanguage['en']!;
}

enum DokaaTradition { all, gelug, nyingma, kagyu }

/// A yearly festival on a fixed lunar date.
class DokaaFestival {
  const DokaaFestival({
    required this.id,
    required this.lunarMonth,
    required this.lunarDay,
    required this.name,
    required this.description,
    this.location,
    this.tradition = DokaaTradition.all,
    this.durationDays = 1,
  });

  factory DokaaFestival.fromJson(Map<String, dynamic> json) => DokaaFestival(
    id: json['id'] as String,
    lunarMonth: json['lunar_month'] as int,
    lunarDay: json['lunar_day'] as int,
    durationDays: json['duration_days'] as int? ?? 1,
    tradition: DokaaTradition.values.byName(
      json['tradition'] as String? ?? 'all',
    ),
    name: DokaaText.fromJson(json['name'] as Map<String, dynamic>),
    description: DokaaText.fromJson(
      json['description'] as Map<String, dynamic>,
    ),
    location: switch (json['location']) {
      final Map<String, dynamic> location => DokaaText.fromJson(location),
      _ => null,
    },
  );

  final String id;
  final int lunarMonth;
  final int lunarDay;
  final int durationDays;
  final DokaaTradition tradition;
  final DokaaText name;
  final DokaaText description;
  final DokaaText? location;
}

/// The festival list in `brand/dokaa/assets/festivals.json`.
class DokaaFestivalList {
  const DokaaFestivalList({required this.festivals, required this.isSample});

  factory DokaaFestivalList.parse(String source) {
    final json = jsonDecode(source) as Map<String, dynamic>;
    return DokaaFestivalList(
      // Anything not explicitly approved is shown as a sample.
      isSample: json['status'] != 'approved',
      festivals: [
        for (final row in json['festivals'] as List)
          DokaaFestival.fromJson(row as Map<String, dynamic>),
      ],
    );
  }

  final List<DokaaFestival> festivals;

  /// True until the Department approves the list; the calendar then says so.
  final bool isSample;
}

/// A festival on its Gregorian dates in one year.
class DokaaFestivalDate {
  const DokaaFestivalDate({required this.festival, required this.start});

  final DokaaFestival festival;
  final DateTime start;

  DateTime get end =>
      DateTime(start.year, start.month, start.day + festival.durationDays - 1);

  bool includes(DateTime date) => !date.isBefore(start) && !date.isAfter(end);
}

/// Lunar days marked auspicious every month.
const dokaaAuspiciousDays = <int, TibetanObservance>{
  8: TibetanObservance.medicineBuddhaDay,
  10: TibetanObservance.guruRinpocheDay,
  15: TibetanObservance.fullMoon,
  25: TibetanObservance.dakiniDay,
  30: TibetanObservance.newMoon,
};

typedef LunarDate = ({int month, int day, bool isLeapMonth});

/// Works out which Gregorian dates festivals and auspicious days fall on.
///
/// The rules below are working assumptions until the Validating Authority
/// approves them (clause 6.3):
/// - a lunar day that occurs twice is observed on its first date;
/// - an omitted lunar day is observed on the date before, or on the date after
///   when it is the first of a month;
/// - festivals aren't observed in an added (leap) month.
class DokaaCalendarRules {
  const DokaaCalendarRules(this._service);

  final TibetanCalendarService _service;

  /// The lunar dates observed on [date]: usually one, none on the second date
  /// of a doubled day, two next to an omitted day.
  List<LunarDate> observedOn(DateTime date) {
    final today = _lunar(date, 0);
    final previous = _lunar(date, -1);
    final next = _lunar(date, 1);
    return [
      if (today.day == 2 && previous.day == 30)
        (month: today.month, day: 1, isLeapMonth: today.isLeapMonth),
      if (today != previous) today,
      if (next.day == today.day + 2 || (today.day == 29 && next.day == 1))
        (
          month: today.month,
          day: today.day + 1,
          isLeapMonth: today.isLeapMonth,
        ),
    ];
  }

  /// The auspicious day on [date], if any.
  TibetanObservance? auspiciousOn(DateTime date) {
    for (final lunar in observedOn(date)) {
      final observance = dokaaAuspiciousDays[lunar.day];
      if (observance != null) return observance;
    }
    return null;
  }

  /// Festivals with at least one day from [from] to [to], by start date.
  List<DokaaFestivalDate> festivalsBetween(
    DateTime from,
    DateTime to,
    List<DokaaFestival> festivals,
  ) {
    if (festivals.isEmpty) return const [];
    // Start early enough to catch one already under way on [from].
    final longest = festivals
        .map((f) => f.durationDays)
        .reduce((a, b) => a > b ? a : b);
    final result = <DokaaFestivalDate>[];
    for (
      var date = DateTime(from.year, from.month, from.day - longest + 1);
      !date.isAfter(to);
      date = DateTime(date.year, date.month, date.day + 1)
    ) {
      final observed = observedOn(date);
      for (final festival in festivals) {
        final matches = observed.any(
          (lunar) =>
              !lunar.isLeapMonth &&
              lunar.month == festival.lunarMonth &&
              lunar.day == festival.lunarDay,
        );
        if (!matches) continue;
        final found = DokaaFestivalDate(festival: festival, start: date);
        if (!found.end.isBefore(from)) result.add(found);
      }
    }
    return result;
  }

  LunarDate _lunar(DateTime date, int offset) {
    final day = _service.fromWestern(
      DateTime(date.year, date.month, date.day + offset),
    );
    return (month: day.month, day: day.day, isLeapMonth: day.isLeapMonth);
  }
}
