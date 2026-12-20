import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_pecha/core/brand/brand.dart';
import 'package:flutter_pecha/core/config/locale/content_language_analytics.dart';
import 'package:flutter_pecha/core/config/locale/locale_notifier.dart';
import 'package:flutter_pecha/core/constants/app_config.dart';
import 'package:flutter_pecha/core/extensions/context_ext.dart';
import 'package:flutter_pecha/features/onboarding/application/onboarding_provider.dart';
import 'package:flutter_pecha/features/onboarding/presentation/utils/onboarding_analytics.dart';
import 'package:flutter_pecha/features/onboarding/presentation/widgets/onboarding_choice_scaffold.dart';
import 'package:flutter_pecha/features/onboarding/presentation/widgets/onboarding_radio_option.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Onboarding screen: choose the app UI language.
class OnboardingScreenLanguage extends ConsumerStatefulWidget {
  const OnboardingScreenLanguage({
    super.key,
    required this.onNext,
    this.stepIndex = 0,
    this.stepCount = 2,
  });

  /// Runs once the language is saved. Continue stays busy until it
  /// completes, since the next page can depend on the language (the live
  /// events are loaded in it).
  final FutureOr<void> Function() onNext;

  /// Position in the progress bar; see [OnboardingChoiceScaffold.stepCount].
  final int stepIndex;
  final int stepCount;

  // Most-used first, the same order as AppLanguage.bundledFallback.
  @visibleForTesting
  static final languages = Brand.filterLanguages(const [
    _LanguageOption(
      locale: Locale(AppConfig.englishLanguageCode),
      label: 'English',
    ),
    _LanguageOption(
      locale: Locale(AppConfig.tibetanLanguageCode),
      label: 'བོད་ཡིག',
    ),
    _LanguageOption(locale: Locale(AppConfig.chineseLanguageCode), label: '中文'),
    _LanguageOption(
      locale: Locale(AppConfig.hindiLanguageCode),
      label: 'हिन्दी',
    ),
    _LanguageOption(
      locale: Locale(AppConfig.nepaliLanguageCode),
      label: 'नेपाली',
    ),
    _LanguageOption(
      locale: Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hans'),
      label: '简体中文',
    ),
    _LanguageOption(
      locale: Locale(AppConfig.mongolianLanguageCode),
      label: 'Монгол',
    ),
    _LanguageOption(locale: Locale(AppConfig.thaiLanguageCode), label: 'ไทย'),
    _LanguageOption(
      locale: Locale(AppConfig.burmeseLanguageCode),
      label: 'မြန်မာ',
    ),
    _LanguageOption(
      locale: Locale(AppConfig.vietnameseLanguageCode),
      label: 'Tiếng Việt',
    ),
    _LanguageOption(
      locale: Locale(AppConfig.marathiLanguageCode),
      label: 'मराठी',
    ),
    _LanguageOption(
      locale: Locale(AppConfig.sinhalaLanguageCode),
      label: 'සිංහල',
    ),
    _LanguageOption(
      locale: Locale(AppConfig.italianLanguageCode),
      label: 'Italiano',
    ),
  ], (option) => option.locale.toLanguageTag());

  @override
  ConsumerState<OnboardingScreenLanguage> createState() =>
      _OnboardingScreenLanguageState();
}

class _OnboardingScreenLanguageState
    extends ConsumerState<OnboardingScreenLanguage> {
  late String _selectedLanguageCode;
  bool _isSubmitting = false;

  @override
  void initState() {
    super.initState();
    // The full tag keeps Simplified Chinese (`zh-Hans`) apart from `zh`.
    final current = ref.read(localeProvider).toLanguageTag();
    final offered = [
      for (final option in OnboardingScreenLanguage.languages)
        option.locale.toLanguageTag(),
    ];
    // A language this app doesn't offer would be saved without a choice.
    _selectedLanguageCode =
        offered.contains(current) || offered.isEmpty ? current : offered.first;
  }

  Future<void> _handleContinue() async {
    // A second tap while the language saves would advance the flow twice.
    if (_isSubmitting) return;
    setState(() => _isSubmitting = true);
    try {
      await ref
          .read(onboardingProvider.notifier)
          .setPreferredLanguage(_selectedLanguageCode);
      // Applies the choice to both the UI locale and the backend content
      // language so they stay in sync from the first screen.
      await selectAppLanguage(
        ref,
        _selectedLanguageCode,
        source: ContentLanguageSource.onboarding,
      );
      if (!mounted) return;
      ref
          .read(onboardingAnalyticsProvider)
          .languageSelected(uiLanguage: _selectedLanguageCode);
      await widget.onNext();
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return OnboardingChoiceScaffold(
      stepIndex: widget.stepIndex,
      stepCount: widget.stepCount,
      title: context.l10n.onboarding_first_question,
      subtitle: context.l10n.onboarding_language_subtitle,
      isSaving: _isSubmitting,
      onContinue: _handleContinue,
      options: Column(
        children: [
          for (final language in OnboardingScreenLanguage.languages)
            OnboardingRadioOption(
              id: language.locale.toLanguageTag(),
              label: language.label,
              selectedId: _selectedLanguageCode,
              onSelect: (id) => setState(() => _selectedLanguageCode = id),
            ),
        ],
      ),
    );
  }
}

class _LanguageOption {
  const _LanguageOption({required this.locale, required this.label});

  final Locale locale;
  final String label;
}
