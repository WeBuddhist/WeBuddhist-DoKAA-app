import 'package:flutter/material.dart';
import 'package:flutter_pecha/core/theme/app_colors.dart';
import 'package:flutter_pecha/core/theme/font_config.dart';
import 'package:flutter_pecha/shared/domain/validators/person_name_validator.dart';

/// Figma: the placeholders use the content (serif) font, 16/24, grey.
TextStyle onboardingPlaceholderStyle(BuildContext context) => TextStyle(
  fontFamily: AppFontConfig.getFontFamily(
    Localizations.localeOf(context).toLanguageTag(),
    FontType.content,
  ),
  fontSize: 16,
  height: 24 / 16,
  color:
      Theme.of(context).brightness == Brightness.dark
          ? AppColors.grey500
          : AppColors.textSecondary,
);

/// The name input of onboarding, styled like `UsernameFormField`.
class OnboardingNameField extends StatelessWidget {
  const OnboardingNameField({
    super.key,
    required this.controller,
    required this.placeholder,
    required this.onChanged,
    this.errorText,
    this.enabled = true,
    this.textInputAction = TextInputAction.next,
    this.onSubmitted,
  });

  final TextEditingController controller;
  final String placeholder;
  final String? errorText;
  final bool enabled;
  final ValueChanged<String> onChanged;
  final TextInputAction textInputAction;
  final ValueChanged<String>? onSubmitted;

  OutlineInputBorder _border(Color color, {double width = 1}) =>
      OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: color, width: width),
      );

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final idle = isDark ? AppColors.grey800 : AppColors.grey300;
    return TextField(
      controller: controller,
      enabled: enabled,
      onChanged: onChanged,
      maxLength: PersonNameValidator.maxLength,
      buildCounter:
          (
            context, {
            required currentLength,
            required isFocused,
            required maxLength,
          }) => null,
      textCapitalization: TextCapitalization.words,
      textInputAction: textInputAction,
      onSubmitted: onSubmitted,
      autofillHints: const [AutofillHints.name],
      decoration: InputDecoration(
        hintText: placeholder,
        hintStyle: onboardingPlaceholderStyle(context),
        errorText: errorText,
        filled: true,
        fillColor:
            isDark ? AppColors.surfaceVariantDark : AppColors.surfaceWhite,
        border: _border(idle),
        enabledBorder: _border(idle),
        disabledBorder: _border(idle),
        focusedBorder: _border(
          isDark ? AppColors.grey600 : AppColors.grey900,
          width: 1.5,
        ),
        errorBorder: _border(Colors.red.shade400),
        focusedErrorBorder: _border(Colors.red.shade400, width: 1.5),
        // Figma: 52 tall, 20 in from the left, 16 from the right.
        contentPadding: const EdgeInsets.fromLTRB(20, 14, 16, 14),
      ),
    );
  }
}
