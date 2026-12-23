import 'dart:io';

import 'package:flutter_pecha/dokaa/calendar/dokaa_festival.dart';
import 'package:flutter_pecha/features/calendar/data/kharag_tibetan_calendar_service.dart';
import 'package:flutter_pecha/features/calendar/domain/models/calendar_event.dart';
import 'package:flutter_pecha/features/calendar/domain/tibetan_calendar_service.dart';
import 'package:flutter_test/flutter_test.dart';

/// Lunar days given one by one from 1 January 2027.
class _FakeService implements TibetanCalendarService {
  _FakeService(this.days);

  final List<(int month, int day, bool leap)> days;

  @override
  TibetanDay fromWestern(DateTime date) {
    final index = DateTime.utc(
      date.year,
      date.month,
      date.day,
    ).difference(DateTime.utc(2027)).inDays.clamp(0, days.length - 1);
    final (month, day, leap) = days[index];
    return TibetanDay(
      year: 2154,
      month: month,
      day: day,
      isLeapMonth: leap,
      isDoubledMonth: false,
      isLeapDay: false,
      isDoubledDay: false,
      isSkippedDay: false,
      isPreviousDaySkipped: false,
      westernDate: date,
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

DokaaFestival _festival(int month, int day, {int duration = 1}) =>
    DokaaFestival(
      id: 'f',
      lunarMonth: month,
      lunarDay: day,
      durationDays: duration,
      name: const DokaaText({'en': 'F'}),
      description: const DokaaText({'en': 'F'}),
    );

void main() {
  DateTime jan(int day) => DateTime(2027, 1, day);

  group('with made-up lunar days', () {
    test('a doubled day is observed on its first date only', () {
      final rules = DokaaCalendarRules(
        _FakeService([
          (1, 9, false),
          (1, 10, false),
          (1, 10, false),
          (1, 11, false),
        ]),
      );
      expect(rules.auspiciousOn(jan(2)), TibetanObservance.guruRinpocheDay);
      expect(rules.auspiciousOn(jan(3)), isNull);
    });

    test('an omitted day is observed on the date before', () {
      final rules = DokaaCalendarRules(
        _FakeService([
          (1, 13, false),
          (1, 14, false),
          (1, 16, false),
          (1, 17, false),
        ]),
      );
      expect(rules.auspiciousOn(jan(2)), TibetanObservance.fullMoon);
      expect(rules.auspiciousOn(jan(3)), isNull);
    });

    test('an omitted 30th is observed on the 29th', () {
      final rules = DokaaCalendarRules(
        _FakeService([
          (1, 28, false),
          (1, 29, false),
          (2, 1, false),
          (2, 2, false),
        ]),
      );
      expect(rules.auspiciousOn(jan(2)), TibetanObservance.newMoon);
    });

    test('a festival on an omitted 1st moves to the 2nd', () {
      final rules = DokaaCalendarRules(
        _FakeService([
          (12, 29, false),
          (12, 30, false),
          (1, 2, false),
          (1, 3, false),
        ]),
      );
      final found = rules.festivalsBetween(jan(1), jan(4), [_festival(1, 1)]);
      expect(found.map((f) => f.start), [jan(3)]);
    });

    test('a festival is not observed in a leap month', () {
      final rules = DokaaCalendarRules(
        _FakeService([
          (4, 14, true),
          (4, 15, true),
          (4, 14, false),
          (4, 15, false),
          (4, 16, false),
        ]),
      );
      final found = rules.festivalsBetween(jan(1), jan(5), [_festival(4, 15)]);
      expect(found.map((f) => f.start), [jan(4)]);
    });

    test('a festival already under way is included', () {
      final rules = DokaaCalendarRules(
        _FakeService([
          (1, 1, false),
          (1, 2, false),
          (1, 3, false),
          (1, 4, false),
        ]),
      );
      final festival = _festival(1, 2, duration: 2);
      expect(rules.festivalsBetween(jan(3), jan(4), [festival]), hasLength(1));
      expect(rules.festivalsBetween(jan(4), jan(4), [festival]), isEmpty);
    });
  });

  group('with the app engine and the bundled festivals', () {
    const service = KharagTibetanCalendarService();
    const rules = DokaaCalendarRules(service);
    final list = DokaaFestivalList.parse(
      File('brand/dokaa/assets/festivals.json').readAsStringSync(),
    );

    test('the bundled list is still marked as a sample', () {
      expect(list.isSample, isTrue);
    });

    test('Losar 2027 is the launch date, 7 February', () {
      final losar = rules.festivalsBetween(
        DateTime(2027),
        DateTime(2027, 12, 31),
        list.festivals.where((f) => f.id == 'losar').toList(),
      );
      expect(losar.map((f) => f.start), [DateTime(2027, 2, 7)]);
    });

    for (final year in [2027, 2028, 2029]) {
      test('every festival falls exactly once in lunar year ${year + 127}', () {
        final from = service.losarForTibetanYear(year + 127);
        final next = service.losarForTibetanYear(year + 128);
        final found = rules.festivalsBetween(
          from,
          DateTime(next.year, next.month, next.day - 1),
          list.festivals,
        );
        final starts = found.where((f) => !f.start.isBefore(from));
        for (final f in starts) {
          printOnFailure('${f.festival.id}: ${f.start}');
        }
        expect(
          starts.map((f) => f.festival.id).toList()..sort(),
          list.festivals.map((f) => f.id).toList()..sort(),
        );
      });
    }
  });
}
