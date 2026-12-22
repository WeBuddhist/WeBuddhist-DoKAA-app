import 'dart:ui';

import 'package:flutter_pecha/core/constants/app_config.dart';
import 'package:flutter_pecha/features/group_profile/domain/entities/group_event.dart';
import 'package:flutter_pecha/features/group_profile/domain/live_events.dart';

/// The events of the first onboarding page: those live now, then those still
/// to come.
class OnboardingEvents {
  const OnboardingEvents({required this.live, required this.upcoming});

  /// Splits [events] by what they are at [now], leaving out those over. An
  /// event inside its dates but outside its daily hours is still to come.
  factory OnboardingEvents.at(List<GroupEvent> events, DateTime now) {
    final upcoming = [
      for (final event in events)
        if (!event.isLiveAt(now) && !event.isOverAt(now)) event,
    ];
    // The backend's order is kept between events that start together.
    final order = {for (final (index, event) in upcoming.indexed) event: index};
    upcoming.sort((a, b) {
      final byStart = _startOf(a).compareTo(_startOf(b));
      return byStart != 0 ? byStart : order[a]! - order[b]!;
    });
    return OnboardingEvents(
      live: liveEventsAt(events, now),
      upcoming: upcoming,
    );
  }

  final List<GroupEvent> live;
  final List<GroupEvent> upcoming;

  bool get isEmpty => live.isEmpty && upcoming.isEmpty;

  /// In the order they are listed.
  List<GroupEvent> get all => [...live, ...upcoming];

  // Without a date, last.
  static DateTime _startOf(GroupEvent event) =>
      (event.isRecurring ? event.occurrenceDate : null) ??
      event.startDate ??
      DateTime.utc(9999);
}

/// The app languages [event] has a title in, spelled as in [offered], the
/// languages the app can be set to.
List<String> eventLanguages(GroupEvent event, Iterable<String> offered) => [
  for (final code in event.titles.keys)
    if (_matching(code, offered) case final String language) language,
];

/// The title of [event] in [language], or the one the backend picked.
String eventTitleIn(GroupEvent event, String language) {
  for (final MapEntry(key: code, value: title) in event.titles.entries) {
    if (_normalised(code) == _normalised(language) && title.trim().isNotEmpty) {
      return title.trim();
    }
  }
  return event.title.trim();
}

/// The language the language page starts on: the link's, then the phone's
/// when [event] has it, then the event's own, then English. Without an event
/// the phone's language when the app has it.
String preselectedLanguage({
  required Iterable<String> offered,
  required Locale phoneLocale,
  GroupEvent? event,
  String? linkLanguage,
}) {
  final fromLink = _matching(linkLanguage, offered);
  if (fromLink != null) return fromLink;
  final english =
      _matching(AppConfig.englishLanguageCode, offered) ?? offered.first;

  final phone = _phoneLanguages(phoneLocale);
  if (event == null) {
    for (final code in phone) {
      if (_matching(code, offered) case final String language) return language;
    }
    return english;
  }

  final languages = eventLanguages(event, offered);
  for (final code in phone) {
    if (_matching(code, languages) case final String language) return language;
  }
  return _matching(event.mainLanguage, offered) ??
      // The only language it has is its main one.
      (languages.length == 1 ? languages.single : null) ??
      english;
}

/// Backend codes come as `ZH-HANS`, the app's are spelled `zh-Hans`.
String? _matching(String? code, Iterable<String> languages) {
  if (code == null) return null;
  for (final language in languages) {
    if (_normalised(language) == _normalised(code)) return language;
  }
  return null;
}

String _normalised(String code) => code.replaceAll('_', '-').toLowerCase();

/// The app codes that fit the phone's language, best first. Chinese comes in
/// two scripts; a reader of one gets the other rather than none.
List<String> _phoneLanguages(Locale locale) {
  if (locale.languageCode != AppConfig.chineseLanguageCode) {
    return [locale.languageCode];
  }
  const traditional = AppConfig.chineseLanguageCode;
  const simplified = AppConfig.simplifiedChineseLanguageCode;
  final isSimplified = switch (locale.scriptCode) {
    'Hans' => true,
    'Hant' => false,
    _ => const {'CN', 'SG', 'MY'}.contains(locale.countryCode),
  };
  return isSimplified ? [simplified, traditional] : [traditional, simplified];
}
