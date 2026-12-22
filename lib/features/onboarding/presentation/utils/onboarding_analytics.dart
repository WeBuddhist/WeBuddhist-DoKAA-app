import 'package:flutter_pecha/core/analytics/analytics_events.dart';
import 'package:flutter_pecha/core/analytics/analytics_providers.dart';
import 'package:flutter_pecha/core/analytics/analytics_service.dart';
import 'package:flutter_pecha/core/analytics/analytics_tracking.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The onboarding pages in the order the wrapper shows them. [liveEvents] is
/// left out for someone who came from an event's link and when there are no
/// events. [profile] is shown to phone accounts only, [guestName] to guests only.
enum OnboardingStep {
  liveEvents,
  profile,
  language,
  tradition,
  guestName;

  /// snake_case, as analytics values are: `live_events`.
  String get key => name.replaceAllMapped(
    RegExp('[A-Z]'),
    (match) => '_${match[0]!.toLowerCase()}',
  );
}

/// Product analytics for onboarding: one method per tracked action, so the
/// event names and their property keys live in one place. Every call fires
/// and forgets; callers fire after the action happened, never optimistically.
///
/// One instance lives for the whole flow, so it carries what
/// `onboarding_completed` needs from earlier pages: when the flow started and
/// how many traditions were chosen.
class OnboardingAnalytics {
  OnboardingAnalytics(this._analytics, {DateTime Function()? now})
    : _now = now ?? DateTime.now;

  final AnalyticsService _analytics;
  final DateTime Function() _now;
  DateTime? _startedAt;
  int _traditionsCount = 0;

  /// The first onboarding page is on screen.
  void onboardingStarted() {
    _startedAt = _now();
    _traditionsCount = 0;
    _analytics.trackInBackground(AnalyticsEvents.onboardingStarted, const {});
  }

  /// [stepIndex] is the wrapper's page index. Not everyone gets every page,
  /// so the same index can name different steps; [step] says which.
  void stepViewed({required OnboardingStep step, required int stepIndex}) {
    _analytics.trackInBackground(AnalyticsEvents.onboardingStepViewed, {
      AnalyticsProperties.step: step.key,
      AnalyticsProperties.stepIndex: stepIndex,
    });
  }

  /// [uiLanguage] is the language code the app switched to.
  void languageSelected({required String uiLanguage}) {
    _analytics.trackInBackground(AnalyticsEvents.onboardingLanguageSelected, {
      AnalyticsProperties.uiLanguage: uiLanguage,
    });
  }

  /// No event: remembered for `onboarding_completed`. Only how many, never
  /// which traditions.
  void traditionsChosen({required int count}) {
    _traditionsCount = count;
  }

  /// The user picked an event, live or coming up, from the onboarding list;
  /// it is joined at the end. [position] is its place in the list (0-based),
  /// [count] the list's length.
  void liveEventSelected({
    required String eventId,
    required int position,
    required int count,
  }) {
    _analytics.trackInBackground(AnalyticsEvents.onboardingLiveEventSelected, {
      AnalyticsProperties.eventId: eventId,
      AnalyticsProperties.position: position,
      AnalyticsProperties.itemCount: count,
    });
  }

  /// Onboarding was marked complete on the server. `duration_ms` is null when
  /// this instance never saw the flow start.
  void onboardingCompleted() {
    final startedAt = _startedAt;
    final now = _now();
    _analytics.trackInBackground(AnalyticsEvents.onboardingCompleted, {
      AnalyticsProperties.durationMs:
          startedAt == null ? null : now.difference(startedAt).inMilliseconds,
      AnalyticsProperties.traditionsCount: _traditionsCount,
      AnalyticsProperties.personSetOnce: {
        AnalyticsProperties.onboardingCompletedAt:
            now.toUtc().toIso8601String(),
      },
    });
  }
}

final onboardingAnalyticsProvider = Provider<OnboardingAnalytics>((ref) {
  return OnboardingAnalytics(ref.watch(analyticsServiceProvider));
});
