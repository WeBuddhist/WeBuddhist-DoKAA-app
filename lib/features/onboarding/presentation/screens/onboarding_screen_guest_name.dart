import 'package:flutter/material.dart';
import 'package:flutter_pecha/core/extensions/context_ext.dart';
import 'package:flutter_pecha/features/onboarding/presentation/widgets/onboarding_choice_scaffold.dart';
import 'package:flutter_pecha/features/onboarding/presentation/widgets/onboarding_name_field.dart';
import 'package:flutter_pecha/shared/domain/validators/person_name_validator.dart';

/// Last onboarding screen, for guests: what to call them. It can be skipped;
/// they are then asked the first time others would see their name.
class OnboardingScreenGuestName extends StatelessWidget {
  const OnboardingScreenGuestName({
    super.key,
    required this.controller,
    required this.onContinue,
    required this.onSkip,
    required this.onBack,
    this.isSaving = false,
    this.stepIndex = 2,
    this.stepCount = 3,
  });

  /// Kept by the wrapper, so going back does not lose what was typed.
  final TextEditingController controller;

  /// Gets the tidied name.
  final ValueChanged<String> onContinue;
  final VoidCallback onSkip;
  final VoidCallback onBack;

  /// Onboarding is being finished from this page.
  final bool isSaving;

  /// Position in the progress bar; see [OnboardingChoiceScaffold.stepCount].
  final int stepIndex;
  final int stepCount;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return ValueListenableBuilder(
      valueListenable: controller,
      builder: (context, value, _) {
        // Any script goes, as on the backend: only the length is limited,
        // which the field does.
        final name = PersonNameValidator.sanitize(value.text);
        void submit() {
          if (name != null && !isSaving) onContinue(name);
        }

        return OnboardingChoiceScaffold(
          stepIndex: stepIndex,
          stepCount: stepCount,
          title: l10n.onboarding_profile_title,
          subtitle: l10n.onboarding_profile_subtitle,
          note: l10n.onboarding_profile_note,
          onBack: onBack,
          continueEnabled: name != null,
          isSaving: isSaving,
          onContinue: submit,
          secondaryAction: OnboardingTextButton(
            label: l10n.onboarding_skip,
            onPressed: isSaving ? null : onSkip,
          ),
          options: OnboardingNameField(
            controller: controller,
            placeholder: l10n.guest_name_hint,
            enabled: !isSaving,
            onChanged: (_) {},
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => submit(),
          ),
        );
      },
    );
  }
}
