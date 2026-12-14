import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_pecha/core/extensions/context_ext.dart';
import 'package:flutter_pecha/features/onboarding/application/tradition_selection_provider.dart';
import 'package:flutter_pecha/features/onboarding/application/tradition_selection_state.dart';
import 'package:flutter_pecha/features/onboarding/presentation/providers/tradition_tag_filter_provider.dart';
import 'package:flutter_pecha/features/onboarding/presentation/providers/user_tradition_codes_provider.dart';
import 'package:flutter_pecha/features/onboarding/presentation/utils/onboarding_analytics.dart';
import 'package:flutter_pecha/features/onboarding/presentation/widgets/onboarding_checkbox_option.dart';
import 'package:flutter_pecha/features/onboarding/presentation/widgets/onboarding_choice_scaffold.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:flutter_pecha/features/onboarding/presentation/utils/tradition_l10n.dart';

/// Onboarding screen: check one or more Buddhist tradition paths.
class OnboardingScreenTradition extends ConsumerStatefulWidget {
  const OnboardingScreenTradition({
    super.key,
    required this.onNext,
    required this.onBack,
    this.stepIndex = 1,
    this.stepCount = 2,
  });

  /// Runs once the traditions are saved. Continue stays busy until it
  /// completes, since the next page can depend on what was saved.
  final FutureOr<void> Function() onNext;
  final VoidCallback onBack;

  /// Position in the progress bar; see [OnboardingChoiceScaffold.stepCount].
  final int stepIndex;
  final int stepCount;

  @override
  ConsumerState<OnboardingScreenTradition> createState() =>
      _OnboardingScreenTraditionState();
}

class _OnboardingScreenTraditionState
    extends ConsumerState<OnboardingScreenTradition> {
  /// True from the moment the saved traditions are handed to
  /// [OnboardingScreenTradition.onNext] until it completes.
  bool _isContinuing = false;

  Future<void> _handleContinue() async {
    if (_isContinuing) return;
    final saved =
        await ref.read(traditionSelectionProvider.notifier).submitSelection();
    // Chant lists and the poems feed are narrowed by the saved traditions,
    // even after a partial save, so both are re-resolved either way.
    ref.invalidate(traditionTagFilterProvider);
    ref.invalidate(userTraditionCodesProvider);
    if (!mounted || !saved) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(context.l10n.something_went_wrong)),
        );
      }
      return;
    }
    // Only a count reaches analytics, never which traditions.
    ref
        .read(onboardingAnalyticsProvider)
        .traditionsChosen(
          count: ref.read(traditionSelectionProvider).selectedCodes.length,
        );
    setState(() => _isContinuing = true);
    try {
      await widget.onNext();
    } finally {
      if (mounted) setState(() => _isContinuing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final selectionState = ref.watch(traditionSelectionProvider);

    ref.listen<TraditionSelectionState>(traditionSelectionProvider, (
      previous,
      next,
    ) {
      if (next.error != null && next.error != previous?.error) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(l10n.something_went_wrong)));
      }
    });

    return OnboardingChoiceScaffold(
      stepIndex: widget.stepIndex,
      stepCount: widget.stepCount,
      title: l10n.onboarding_tradition_title,
      subtitle: l10n.onboarding_tradition_subtitle,
      onBack: widget.onBack,
      continueEnabled: selectionState.hasSelection,
      isSaving: selectionState.isSaving || _isContinuing,
      onContinue: _handleContinue,
      options: _buildOptions(context, selectionState),
    );
  }

  Widget _buildOptions(
    BuildContext context,
    TraditionSelectionState selectionState,
  ) {
    if (selectionState.isLoading) {
      return const Padding(
        padding: EdgeInsets.only(top: 48),
        child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
      );
    }

    if (selectionState.error != null && selectionState.paths.isEmpty) {
      return Center(
        child: TextButton(
          onPressed:
              () => ref.read(traditionSelectionProvider.notifier).loadPaths(),
          child: Text(context.l10n.something_went_wrong),
        ),
      );
    }

    final l10n = context.l10n;
    final notifier = ref.read(traditionSelectionProvider.notifier);
    // Choices stay fixed while saving so what is sent matches what is shown.
    final isSaving = selectionState.isSaving || _isContinuing;

    return Column(
      children: [
        for (final path in selectionState.paths)
          OnboardingCheckboxOption(
            label: traditionLabel(l10n, path.code, serverName: path.title),
            isChecked: selectionState.selectedCodes.contains(path.code),
            onTap: isSaving ? null : () => notifier.toggleTradition(path.code),
          ),
        OnboardingCheckboxOption(
          label: l10n.onboarding_tradition_show_all_title,
          isChecked: selectionState.isAllSelected,
          onTap: isSaving ? null : notifier.toggleAll,
          bordered: false,
        ),
      ],
    );
  }
}
