import 'package:flutter/material.dart';
import 'package:flutter_pecha/core/config/locale/locale_notifier.dart';
import 'package:flutter_pecha/core/extensions/context_ext.dart';
import 'package:flutter_pecha/features/group_profile/domain/entities/group_event.dart';
import 'package:flutter_pecha/features/onboarding/application/tradition_selection_provider.dart';
import 'package:flutter_pecha/features/onboarding/application/tradition_selection_state.dart';
import 'package:flutter_pecha/features/onboarding/domain/onboarding_events.dart';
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
    this.event,
    this.isSaving = false,
    this.stepIndex = 1,
    this.stepCount = 2,
  });

  /// Continue. The choice stays in [traditionSelectionProvider]; it is saved
  /// at the end of onboarding.
  final VoidCallback onNext;
  final VoidCallback onBack;

  /// The event the person came for, whose space's tradition is checked to
  /// begin with; a line says so.
  final GroupEvent? event;

  /// Onboarding is being finished from this page.
  final bool isSaving;

  /// Position in the progress bar; see [OnboardingChoiceScaffold.stepCount].
  final int stepIndex;
  final int stepCount;

  @override
  ConsumerState<OnboardingScreenTradition> createState() =>
      _OnboardingScreenTraditionState();
}

class _OnboardingScreenTraditionState
    extends ConsumerState<OnboardingScreenTradition> {
  @override
  void initState() {
    super.initState();
    // The paths are loaded as onboarding opens, maybe without a connection:
    // try again now they are needed.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final selection = ref.read(traditionSelectionProvider);
      if (selection.paths.isEmpty && !selection.isLoading) {
        ref.read(traditionSelectionProvider.notifier).loadPaths();
      }
    });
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
        showOnboardingMessage(context, l10n.something_went_wrong);
      }
    });

    return OnboardingChoiceScaffold(
      stepIndex: widget.stepIndex,
      stepCount: widget.stepCount,
      title: l10n.onboarding_tradition_title,
      subtitle: l10n.onboarding_tradition_subtitle,
      note: _eventNote(context, selectionState),
      onBack: widget.onBack,
      continueEnabled: selectionState.hasSelection && !selectionState.isLoading,
      isSaving: widget.isSaving,
      onContinue: widget.onNext,
      options: _buildOptions(context, selectionState),
    );
  }

  /// Why a tradition is already checked, once the paths are there to name it.
  String? _eventNote(BuildContext context, TraditionSelectionState selection) {
    final event = widget.event;
    final code = event?.traditionCode?.trim();
    if (event == null || code == null) return null;
    final path = selection.paths.where((p) => p.code == code).firstOrNull;
    if (path == null) return null;
    final l10n = context.l10n;
    return l10n.onboarding_tradition_match_note(
      traditionLabel(l10n, path.code, serverName: path.title),
      eventTitleIn(event, ref.watch(contentLanguageProvider)),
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
    final isSaving = widget.isSaving;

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
