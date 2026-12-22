import 'package:flutter_pecha/features/onboarding/presentation/utils/onboarding_analytics.dart';

/// The onboarding pages, in order.
///
/// - [showsEvents]: there are events to choose from and the person did not
///   come from one's link.
/// - [hasFullAccount]: they signed in during onboarding. Guests get
///   [OnboardingStep.guestName] last, where they can say what to call them; an
///   account has a name.
/// - [signInMethod]: what was stored under `StorageKeys.signInMethod` at
///   sign-in: `google`, `apple`, `phone` or `email`. A phone sign-in shares
///   no name, so a phone account is made with a placeholder name and a
///   generated username, which are chosen on [OnboardingStep.profile].
List<OnboardingStep> onboardingStepsFor({
  required bool showsEvents,
  required bool hasFullAccount,
  String? signInMethod,
}) => [
  if (showsEvents) OnboardingStep.liveEvents,
  if (hasFullAccount && signInMethod == 'phone') OnboardingStep.profile,
  OnboardingStep.language,
  OnboardingStep.tradition,
  if (!hasFullAccount) OnboardingStep.guestName,
];
