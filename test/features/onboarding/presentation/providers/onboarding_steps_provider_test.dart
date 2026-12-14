import 'package:flutter_pecha/features/onboarding/presentation/providers/onboarding_steps_provider.dart';
import 'package:flutter_pecha/features/onboarding/presentation/utils/onboarding_analytics.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('a phone account sets its name after the welcome page', () {
    expect(onboardingStepsFor('phone'), [
      OnboardingStep.welcome,
      OnboardingStep.profile,
      OnboardingStep.language,
      OnboardingStep.tradition,
    ]);
  });

  test('other accounts skip the profile page', () {
    for (final signInMethod in ['google', 'apple', 'sms', null]) {
      expect(
        onboardingStepsFor(signInMethod),
        isNot(contains(OnboardingStep.profile)),
        reason: '$signInMethod',
      );
    }
  });

  test('live events go between language and tradition when there are any', () {
    expect(onboardingStepsFor('google', hasLiveEvents: true), [
      OnboardingStep.welcome,
      OnboardingStep.language,
      OnboardingStep.liveEvents,
      OnboardingStep.tradition,
    ]);
    expect(onboardingStepsFor('phone', hasLiveEvents: true).sublist(2), [
      OnboardingStep.language,
      OnboardingStep.liveEvents,
      OnboardingStep.tradition,
    ]);
  });

  test('no live events page without live events', () {
    for (final signInMethod in ['google', 'apple', 'phone', null]) {
      expect(
        onboardingStepsFor(signInMethod),
        isNot(contains(OnboardingStep.liveEvents)),
        reason: '$signInMethod',
      );
    }
  });
}
