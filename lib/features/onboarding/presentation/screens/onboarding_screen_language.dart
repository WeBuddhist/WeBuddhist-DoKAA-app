import 'package:flutter/material.dart';
import 'package:flutter_pecha/core/brand/brand.dart';
import 'package:flutter_pecha/core/config/locale/content_language_analytics.dart';
import 'package:flutter_pecha/core/config/locale/locale_notifier.dart';
import 'package:flutter_pecha/core/constants/app_config.dart';
import 'package:flutter_pecha/core/extensions/context_ext.dart';
import 'package:flutter_pecha/features/group_profile/domain/entities/group_event.dart';
import 'package:flutter_pecha/features/onboarding/application/onboarding_provider.dart';
import 'package:flutter_pecha/features/onboarding/domain/onboarding_events.dart';
import 'package:flutter_pecha/features/onboarding/presentation/utils/onboarding_analytics.dart';
import 'package:flutter_pecha/features/onboarding/presentation/widgets/onboarding_choice_scaffold.dart';
import 'package:flutter_pecha/features/onboarding/presentation/widgets/onboarding_radio_option.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Onboarding screen: choose the app UI language.
class OnboardingScreenLanguage extends ConsumerStatefulWidget {
  const OnboardingScreenLanguage({
    super.key,
    required this.selected,
    required this.onSelect,
    required this.onNext,
    this.onBack,
    this.event,
    this.isLoading = false,
    this.stepIndex = 0,
    this.stepCount = 2,
  });

  /// The checked language, one of [offeredCodes]. The wrapper keeps it, since
  /// the page can be left and come back to.
  final String selected;
  final ValueChanged<String> onSelect;

  /// Runs once the language is applied.
  final VoidCallback onNext;
  final VoidCallback? onBack;

  /// The event the person came for: its languages are listed first, and a
  /// line names them.
  final GroupEvent? event;

  /// The event of the link the person came from is still being loaded; it can
  /// change what is checked and listed first.
  final bool isLoading;

  /// Position in the progress bar; see [OnboardingChoiceScaffold.stepCount].
  final int stepIndex;
  final int stepCount;

  /// The codes the app can be set to, in the order they are listed. The full
  /// tag keeps Simplified Chinese (`zh-Hans`) apart from `zh`.
  static List<String> get offeredCodes => [
    for (final option in languages) option.code,
  ];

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
  bool _isSubmitting = false;

  Future<void> _handleContinue() async {
    // A second tap while the language is applied would advance the flow twice.
    if (_isSubmitting) return;
    setState(() => _isSubmitting = true);
    final selected = widget.selected;
    try {
      await ref
          .read(onboardingProvider.notifier)
          .setPreferredLanguage(selected);
      // Applies the choice to both the UI locale and the backend content
      // language so they stay in sync from the first screen. The account
      // gets it at the end of onboarding.
      if (!mounted) return;
      await selectAppLanguage(
        ref,
        selected,
        source: ContentLanguageSource.onboarding,
        syncAccount: false,
      );
      if (!mounted) return;
      ref
          .read(onboardingAnalyticsProvider)
          .languageSelected(uiLanguage: selected);
      widget.onNext();
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  /// "{event} is in English, 中文 and བོད་ཡིག."
  String? _eventNote(BuildContext context, List<_LanguageOption> languages) {
    final event = widget.event;
    if (event == null || languages.isEmpty) return null;
    final l10n = context.l10n;
    final labels = [for (final language in languages) language.label];
    final isChinese = Localizations.localeOf(context).languageCode == 'zh';
    final last = labels.removeLast();
    return l10n.onboarding_event_languages_note(
      eventTitleIn(event, ref.watch(contentLanguageProvider)),
      labels.isEmpty
          ? last
          : l10n.onboarding_list_last(
            labels.join(isChinese ? '、' : ', '),
            last,
          ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final event = widget.event;
    final spoken =
        event == null
            ? const <String>[]
            : eventLanguages(event, OnboardingScreenLanguage.offeredCodes);
    // Both keep the list's own order.
    final eventFirst = [
      for (final language in OnboardingScreenLanguage.languages)
        if (spoken.contains(language.code)) language,
    ];
    final options = [
      ...eventFirst,
      for (final language in OnboardingScreenLanguage.languages)
        if (!spoken.contains(language.code)) language,
    ];

    return OnboardingChoiceScaffold(
      stepIndex: widget.stepIndex,
      stepCount: widget.stepCount,
      title: context.l10n.onboarding_first_question,
      subtitle: context.l10n.onboarding_language_subtitle,
      note: _eventNote(context, eventFirst),
      isSaving: _isSubmitting,
      continueEnabled: !widget.isLoading,
      onBack: widget.onBack,
      onContinue: _handleContinue,
      options:
          widget.isLoading
              ? const Padding(
                padding: EdgeInsets.only(top: 48),
                child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
              )
              : Column(
                children: [
                  for (final language in options)
                    OnboardingRadioOption(
                      id: language.code,
                      label: language.label,
                      selectedId: widget.selected,
                      onSelect: _isSubmitting ? (_) {} : widget.onSelect,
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

  String get code => locale.toLanguageTag();
}
