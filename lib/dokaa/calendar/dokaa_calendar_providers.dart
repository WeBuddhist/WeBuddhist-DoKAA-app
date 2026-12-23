import 'package:flutter/services.dart';
import 'package:flutter_pecha/dokaa/calendar/dokaa_festival.dart';
import 'package:flutter_pecha/features/calendar/domain/entities/tibetan_calendar_day.dart';
import 'package:flutter_pecha/features/calendar/domain/models/calendar_event.dart';
import 'package:flutter_pecha/features/calendar/presentation/providers/tibetan_calendar_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

final dokaaFestivalListProvider = FutureProvider<DokaaFestivalList>(
  (ref) async => DokaaFestivalList.parse(
    await rootBundle.loadString('brand/dokaa/assets/festivals.json'),
  ),
);

final dokaaCalendarRulesProvider = Provider<DokaaCalendarRules>(
  (ref) => DokaaCalendarRules(ref.watch(tibetanCalendarServiceProvider)),
);

/// The lunar day of [date], from the app's own engine (Phugpa), so the
/// calendar works offline and always agrees with its festival dates.
final dokaaLunarDayProvider = Provider.family<TibetanCalendarDay, DateTime>(
  (ref, date) => TibetanCalendarDay.fromEngine(
    date,
    ref.watch(tibetanCalendarServiceProvider),
  ),
);

/// What the grid marks in one Gregorian month, by date.
typedef DokaaMonth =
    ({
      Map<DateTime, TibetanObservance> auspicious,
      List<DokaaFestivalDate> festivals,
    });

final dokaaMonthProvider = Provider.family<DokaaMonth, DateTime>((ref, month) {
  final rules = ref.watch(dokaaCalendarRulesProvider);
  final list = ref.watch(dokaaFestivalListProvider).valueOrNull;
  final last = DateTime(month.year, month.month + 1, 0);
  return (
    auspicious: {
      for (var d = 1; d <= last.day; d++)
        if (rules.auspiciousOn(DateTime(month.year, month.month, d))
            case final observance?)
          DateTime(month.year, month.month, d): observance,
    },
    festivals: rules.festivalsBetween(
      DateTime(month.year, month.month),
      last,
      list?.festivals ?? const [],
    ),
  );
});

/// The festivals of the coming year from [today], soonest first.
final dokaaUpcomingFestivalsProvider =
    Provider.family<List<DokaaFestivalDate>, DateTime>((ref, today) {
      final list = ref.watch(dokaaFestivalListProvider).valueOrNull;
      return ref
          .watch(dokaaCalendarRulesProvider)
          .festivalsBetween(
            today,
            DateTime(today.year + 1, today.month, today.day),
            list?.festivals ?? const [],
          );
    });
