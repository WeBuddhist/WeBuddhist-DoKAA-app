import 'package:flutter_pecha/core/analytics/analytics_events.dart';
import 'package:flutter_pecha/features/onboarding/presentation/utils/onboarding_analytics.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../../core/analytics/recording_analytics_service.dart';

void main() {
  late RecordingAnalyticsService service;
  late DateTime now;
  late OnboardingAnalytics analytics;

  setUp(() {
    service = RecordingAnalyticsService();
    now = DateTime(2026, 9, 24, 10);
    analytics = OnboardingAnalytics(service, now: () => now);
  });

  test('onboardingStarted has no properties', () {
    analytics.onboardingStarted();

    expect(service.eventNames, [AnalyticsEvents.onboardingStarted]);
    expect(service.events.single.properties, isEmpty);
  });

  test('stepViewed sends the step and its wrapper index', () {
    analytics.stepViewed(step: OnboardingStep.liveEvents, stepIndex: 0);
    analytics.stepViewed(step: OnboardingStep.tradition, stepIndex: 3);

    expect(service.eventNames, [
      AnalyticsEvents.onboardingStepViewed,
      AnalyticsEvents.onboardingStepViewed,
    ]);
    expect(service.events.first.properties, {
      'step': 'live_events',
      'step_index': 0,
    });
    expect(service.events.last.properties, {
      'step': 'tradition',
      'step_index': 3,
    });
  });

  test('every wrapper page has a snake_case key', () {
    for (final step in OnboardingStep.values) {
      expect(step.key, matches(RegExp(r'^[a-z_]+$')));
    }
  });

  test('the events and name pages have their own keys', () {
    expect(OnboardingStep.liveEvents.key, 'live_events');
    expect(OnboardingStep.guestName.key, 'guest_name');
  });

  test('liveEventSelected carries the event and its place in the list', () {
    analytics.liveEventSelected(eventId: 'e1', position: 2, count: 5);

    expect(service.eventNames, [AnalyticsEvents.onboardingLiveEventSelected]);
    expect(service.events.single.properties, {
      'event_id': 'e1',
      'position': 2,
      'item_count': 5,
    });
  });

  test('languageSelected carries the language code', () {
    analytics.languageSelected(uiLanguage: 'bo');

    expect(service.eventNames, [AnalyticsEvents.onboardingLanguageSelected]);
    expect(service.events.single.properties, {'ui_language': 'bo'});
  });

  test('onboardingCompleted measures from the start and counts traditions', () {
    analytics.onboardingStarted();
    analytics.traditionsChosen(count: 1);
    now = now.add(const Duration(seconds: 42));

    analytics.onboardingCompleted();

    expect(service.events.last.name, AnalyticsEvents.onboardingCompleted);
    expect(service.events.last.properties, {
      'duration_ms': 42000,
      'traditions_count': 1,
      r'$set_once': {
        'onboarding_completed_at': now.toUtc().toIso8601String(),
      },
    });
  });

  test('completing without a seen start has no duration', () {
    analytics.onboardingCompleted();

    expect(service.events.single.properties, {
      'duration_ms': null,
      'traditions_count': 0,
      r'$set_once': {
        'onboarding_completed_at': now.toUtc().toIso8601String(),
      },
    });
  });

  test('a new start forgets the previous traditions count', () {
    analytics.onboardingStarted();
    analytics.traditionsChosen(count: 1);
    analytics.onboardingStarted();
    analytics.onboardingCompleted();

    expect(service.events.last.properties['traditions_count'], 0);
  });
}
