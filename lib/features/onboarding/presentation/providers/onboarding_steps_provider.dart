import 'package:flutter_pecha/core/storage/preferences_service.dart';
import 'package:flutter_pecha/core/storage/storage_keys.dart';
import 'package:flutter_pecha/features/onboarding/presentation/utils/onboarding_analytics.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// The onboarding pages for the signed-in account, in order.
///
/// A phone sign-in shares no name, so a phone account is created with a
/// placeholder name and a generated username; phone accounts pick their own
/// display name and username on an extra [OnboardingStep.profile] page.
/// Accounts that already finished onboarding never see it.
///
/// The argument says whether events are live; see [onboardingStepsFor].
final onboardingStepsProvider = Provider.autoDispose
    .family<List<OnboardingStep>, bool>((ref, hasLiveEvents) {
      // Stored at sign-in, before auth state flips, so it is set by the time
      // onboarding opens.
      final signInMethod = SharedPreferencesService.instance.getSync<String>(
        StorageKeys.signInMethod,
      );
      return onboardingStepsFor(signInMethod, hasLiveEvents: hasLiveEvents);
    });

/// Tradition is the last page: its Continue completes onboarding.
///
/// [signInMethod] is what was stored under [StorageKeys.signInMethod] at
/// sign-in: `google`, `apple`, `phone` or `email`. [hasLiveEvents] adds the live
/// events page before Tradition; the wrapper sets it when Language's
/// Continue is tapped. Picking an event there saves its space's tradition and
/// ends onboarding, so Tradition is only reached through "Maybe later".
List<OnboardingStep> onboardingStepsFor(
  String? signInMethod, {
  bool hasLiveEvents = false,
}) {
  final isPhoneAccount = signInMethod == 'phone';
  return [
    OnboardingStep.welcome,
    if (isPhoneAccount) OnboardingStep.profile,
    OnboardingStep.language,
    if (hasLiveEvents) OnboardingStep.liveEvents,
    OnboardingStep.tradition,
  ];
}
