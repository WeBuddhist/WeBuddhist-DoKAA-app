import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_pecha/core/extensions/context_ext.dart';
import 'package:flutter_pecha/core/theme/app_colors.dart';
import 'package:flutter_pecha/features/onboarding/presentation/widgets/onboarding_progress_bar.dart';

/// Shared chrome for the onboarding steps: progress with an optional back
/// chevron, title, options, a pill Continue and an optional small text button
/// under it.
///
/// Sizes follow the Figma "Onboarding" frames (390 × 844). Their top bar sits
/// 76 pt from the top on pages without a back chevron (the first one) and
/// 66 pt on pages with one; the button bottom is 74 pt from the bottom. The iPhone safe area takes 47 and 34 of
/// that, so the rest is padding here.
class OnboardingChoiceScaffold extends StatelessWidget {
  const OnboardingChoiceScaffold({
    super.key,
    required this.stepIndex,
    required this.title,
    required this.options,
    required this.onContinue,
    this.stepCount = 2,
    this.subtitle,
    this.note,
    this.onBack,
    this.continueEnabled = true,
    this.isSaving = false,
    this.continueLabel,
    this.secondaryAction,
  });

  /// Title color on light backgrounds (Figma "dark-bg").
  static const _titleColor = Color(0xFF020C1D);

  /// Steps in the progress bar.
  final int stepCount;

  /// Zero-based index within [stepCount].
  final int stepIndex;
  final String title;
  final String? subtitle;

  /// Smaller line under [subtitle].
  final String? note;
  final Widget options;
  final VoidCallback? onContinue;
  final VoidCallback? onBack;
  final bool continueEnabled;
  final bool isSaving;

  /// The button's text; null shows "Continue".
  final String? continueLabel;

  /// The text button under the pill; see [OnboardingTextButton].
  final Widget? secondaryAction;

  /// Figma: the pill ends 74 from the phone's bottom, 34 of it safe area.
  static const _belowPill = 40.0;

  /// The text button ends 22 from the phone's bottom, 12 into the 34 safe
  /// area.
  static const _secondaryIntoSafeArea = 12.0;

  @override
  Widget build(BuildContext context) {
    final onSurface = Theme.of(context).colorScheme.onSurface;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final secondary =
        isDark ? onSurface.withValues(alpha: 0.6) : AppColors.textSecondary;
    final canContinue = continueEnabled && !isSaving && onContinue != null;
    // The back chevron needs a 48-tall tap target. It is centred on the
    // 24-tall progress row, so that row grows by 12 on each side and the
    // padding around it shrinks by the same amount: the bar and the title
    // stay where Figma puts them, which on back pages is 10 higher.
    final hasBack = onBack != null;
    final rowHeight = hasBack ? 48.0 : 24.0;
    final safeBottom = MediaQuery.paddingOf(context).bottom;

    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      body: SafeArea(
        // Added below, where the text button may reach into it.
        bottom: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // The whole page scrolls, not just the options: with the keyboard
            // open a small phone has less height than the heading needs.
            Expanded(
              child: SingleChildScrollView(
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                // With back: 7 + 12 above the bar = 19, so the bar sits at
                // 47 + 19 = 66. Without: 29, so it sits at 76.
                padding: EdgeInsets.fromLTRB(20, hasBack ? 7 : 29, 20, 0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      height: rowHeight,
                      child: Row(
                        children: [
                          if (hasBack)
                            GestureDetector(
                              // Ignored while saving, like Continue: on the
                              // last page the save completes onboarding, and
                              // going back mid-save would leave a page the
                              // save then moves on from.
                              onTap: isSaving ? null : onBack,
                              behavior: HitTestBehavior.opaque,
                              // 40 wide: the 24 glyph plus the 16 gap to the
                              // bar, so both keep their place.
                              child: SizedBox(
                                width: 40,
                                height: rowHeight,
                                child: Align(
                                  alignment: Alignment.centerLeft,
                                  child: Icon(
                                    Icons.chevron_left,
                                    size: 24,
                                    color: onSurface,
                                  ),
                                ),
                              ),
                            ),
                          Expanded(
                            child: OnboardingProgressBar(
                              currentStep: stepIndex,
                              totalSteps: stepCount,
                            ),
                          ),
                        ],
                      ),
                    ),
                    SizedBox(height: hasBack ? 32 : 44),
                    Text(
                      title,
                      strutStyle: context.tibetanStrutStyle(34, compact: true),
                      style: TextStyle(
                        fontSize: 34,
                        fontWeight: FontWeight.w700,
                        color: isDark ? onSurface : _titleColor,
                        height: 42 / 34,
                      ),
                    ),
                    if (subtitle != null) ...[
                      const SizedBox(height: 8),
                      Text(
                        subtitle!,
                        strutStyle: context.tibetanStrutStyle(18),
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w400,
                          color: secondary,
                          height: 22 / 18,
                        ),
                      ),
                    ],
                    if (note != null) ...[
                      const SizedBox(height: 8),
                      Text(
                        note!,
                        strutStyle: context.tibetanStrutStyle(14),
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w400,
                          color: secondary,
                          height: 20 / 14,
                        ),
                      ),
                    ],
                    const SizedBox(height: 24),
                    options,
                  ],
                ),
              ),
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(
                30,
                12,
                30,
                secondaryAction == null ? safeBottom + _belowPill : 8,
              ),
              child: _ContinueButton(
                label: continueLabel ?? context.l10n.onboarding_continue,
                enabled: canContinue,
                isSaving: isSaving,
                onPressed: onContinue,
              ),
            ),
            if (secondaryAction != null)
              Padding(
                padding: EdgeInsets.fromLTRB(
                  30,
                  0,
                  30,
                  math.max(0, safeBottom - _secondaryIntoSafeArea),
                ),
                child: Center(child: secondaryAction),
              ),
          ],
        ),
      ),
    );
  }
}

/// Shows [text] just above the buttons of an onboarding page, so what it asks
/// for, trying again, can be done while it is up.
void showOnboardingMessage(BuildContext context, String text) {
  // The pill, the small button under it and the space around them.
  const buttons = 12.0 + 54 + 8 + 48 + 8;
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(text),
        behavior: SnackBarBehavior.floating,
        margin: EdgeInsets.fromLTRB(
          16,
          0,
          16,
          buttons + MediaQuery.paddingOf(context).bottom,
        ),
      ),
    );
}

/// The small text button under the pill: "Skip", or "Have an account? Log in"
/// with [prefix] in grey.
class OnboardingTextButton extends StatelessWidget {
  const OnboardingTextButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.prefix,
  });

  final String label;
  final String? prefix;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final prefix = this.prefix;
    return TextButton(
      onPressed: onPressed,
      style: TextButton.styleFrom(
        minimumSize: const Size(0, 44),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500),
      ),
      child: Text.rich(
        TextSpan(
          children: [
            if (prefix != null)
              TextSpan(
                text: '$prefix ',
                style: TextStyle(
                  fontWeight: FontWeight.w400,
                  color:
                      isDark
                          ? theme.colorScheme.onSurface.withValues(alpha: 0.6)
                          : AppColors.textSecondary,
                ),
              ),
            TextSpan(text: label),
          ],
        ),
        textAlign: TextAlign.center,
      ),
    );
  }
}

class _ContinueButton extends StatelessWidget {
  const _ContinueButton({
    required this.label,
    required this.enabled,
    required this.isSaving,
    required this.onPressed,
  });

  final String label;
  final bool enabled;
  final bool isSaving;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return SizedBox(
      width: double.infinity,
      height: 54,
      child: ElevatedButton(
        onPressed: enabled ? onPressed : null,
        style: ElevatedButton.styleFrom(
          backgroundColor: AppColors.brandblue,
          disabledBackgroundColor:
              isDark ? AppColors.surfaceVariantDark : AppColors.greyLight,
          foregroundColor: Colors.white,
          disabledForegroundColor:
              isDark ? AppColors.grey800 : AppColors.grey500,
          elevation: 0,
          shape: const StadiumBorder(),
        ),
        child:
            isSaving
                ? const SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.white,
                  ),
                )
                : Text(
                  label,
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w600,
                    height: 22 / 18,
                  ),
                ),
      ),
    );
  }
}
