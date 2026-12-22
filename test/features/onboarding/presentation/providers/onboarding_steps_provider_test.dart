import 'package:flutter_pecha/features/onboarding/presentation/providers/onboarding_steps_provider.dart';
import 'package:flutter_pecha/features/onboarding/presentation/utils/onboarding_analytics.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('from the store: events, language, tradition, then the name', () {
    expect(onboardingStepsFor(showsEvents: true, hasFullAccount: false), [
      OnboardingStep.liveEvents,
      OnboardingStep.language,
      OnboardingStep.tradition,
      OnboardingStep.guestName,
    ]);
  });

  test('from a link, or without events, there is no list', () {
    expect(onboardingStepsFor(showsEvents: false, hasFullAccount: false), [
      OnboardingStep.language,
      OnboardingStep.tradition,
      OnboardingStep.guestName,
    ]);
  });

  test('an account has a name, except one made by phone', () {
    for (final signInMethod in ['google', 'apple', 'email', null]) {
      expect(
        onboardingStepsFor(
          showsEvents: false,
          hasFullAccount: true,
          signInMethod: signInMethod,
        ),
        [OnboardingStep.language, OnboardingStep.tradition],
        reason: '$signInMethod',
      );
    }
    expect(
      onboardingStepsFor(
        showsEvents: true,
        hasFullAccount: true,
        signInMethod: 'phone',
      ),
      [
        OnboardingStep.liveEvents,
        OnboardingStep.profile,
        OnboardingStep.language,
        OnboardingStep.tradition,
      ],
    );
  });

  test('a guest who once signed in by phone still gets the guest pages', () {
    expect(
      onboardingStepsFor(
        showsEvents: false,
        hasFullAccount: false,
        signInMethod: 'phone',
      ),
      isNot(contains(OnboardingStep.profile)),
    );
  });
}
