import 'dart:ui';

import 'package:flutter_pecha/features/group_profile/domain/entities/group_event.dart';
import 'package:flutter_pecha/features/onboarding/domain/onboarding_events.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:timezone/data/latest.dart' as tz;

const _offered = ['en', 'bo', 'zh', 'hi', 'zh-Hans'];

GroupEvent _event(
  String id, {
  DateTime? start,
  DateTime? end,
  String? startTime,
  String? endTime,
  String title = '',
  String? mainLanguage,
  Map<String, String> titles = const {},
}) => GroupEvent(
  id: id,
  groupId: 'g',
  title: title,
  startDate: start,
  endDate: end,
  timezone: 'UTC',
  startTime: startTime,
  endTime: endTime,
  mainLanguage: mainLanguage,
  titles: titles,
);

void main() {
  setUpAll(tz.initializeTimeZones);

  final now = DateTime.utc(2026, 12, 22, 10);

  test('splits live from coming up, soonest first, without those over', () {
    final events = OnboardingEvents.at([
      _event('later', start: DateTime.utc(2027, 1, 5)),
      _event('soon', start: DateTime.utc(2026, 12, 25)),
      _event(
        'live',
        start: DateTime.utc(2026, 12, 20),
        end: DateTime.utc(2026, 12, 30),
      ),
      _event(
        'over',
        start: DateTime.utc(2026, 12, 1),
        end: DateTime.utc(2026, 12, 21),
      ),
      // Inside its dates, but tonight.
      _event(
        'tonight',
        start: DateTime.utc(2026, 12, 21),
        end: DateTime.utc(2026, 12, 30),
        startTime: '18:00',
        endTime: '20:00',
      ),
    ], now);

    expect([for (final e in events.live) e.id], ['live']);
    expect(
      [for (final e in events.upcoming) e.id],
      ['tonight', 'soon', 'later'],
    );
    expect(events.isEmpty, isFalse);
    expect(OnboardingEvents.at(const [], now).isEmpty, isTrue);
  });

  test('reads backend codes as the app spells them', () {
    final event = _event(
      'e',
      title: 'Fallback',
      titles: {'EN': 'Monlam', 'ZH-HANS': '祈愿', 'FR': 'Prière', 'BO': ' '},
    );
    expect(eventLanguages(event, _offered), ['en', 'zh-Hans', 'bo']);
    expect(eventTitleIn(event, 'zh-Hans'), '祈愿');
    // Blank, or not there: the one the backend picked.
    expect(eventTitleIn(event, 'bo'), 'Fallback');
    expect(eventTitleIn(event, 'hi'), 'Fallback');
  });

  group('the language checked to begin with', () {
    final monlam = _event(
      'e',
      mainLanguage: 'BO',
      titles: {'BO': 'a', 'EN': 'b', 'ZH': 'c'},
    );

    String pick(Locale phone, {GroupEvent? event, String? link}) =>
        preselectedLanguage(
          offered: _offered,
          phoneLocale: phone,
          event: event,
          linkLanguage: link,
        );

    test("is the link's before the phone's", () {
      expect(pick(const Locale('en'), event: monlam, link: 'zh'), 'zh');
      // One the app does not have says nothing.
      expect(pick(const Locale('en'), event: monlam, link: 'xx'), 'en');
    });

    test("is the phone's when the event has it, else the event's own", () {
      expect(pick(const Locale('zh', 'TW'), event: monlam), 'zh');
      expect(pick(const Locale('hi'), event: monlam), 'bo');
    });

    test('is the only language of an event that names no main one', () {
      final hindi = _event('e', titles: {'HI': 'x'});
      expect(pick(const Locale('fr'), event: hindi), 'hi');
    });

    test('is English when nothing else says', () {
      final two = _event('e', titles: {'HI': 'x', 'BO': 'y'});
      expect(pick(const Locale('fr'), event: two), 'en');
      expect(pick(const Locale('fr')), 'en');
    });

    test("without an event is the phone's, with its script of Chinese", () {
      expect(pick(const Locale('hi')), 'hi');
      expect(pick(const Locale('zh', 'CN')), 'zh-Hans');
      expect(pick(const Locale('zh', 'TW')), 'zh');
      expect(
        pick(const Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hans')),
        'zh-Hans',
      );
    });
  });
}
