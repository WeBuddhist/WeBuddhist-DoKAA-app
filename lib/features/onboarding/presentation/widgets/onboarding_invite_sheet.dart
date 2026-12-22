import 'package:flutter/material.dart';
import 'package:flutter_pecha/core/extensions/context_ext.dart';
import 'package:flutter_pecha/core/theme/app_colors.dart';
import 'package:flutter_pecha/features/group_profile/domain/entities/group_event.dart';
import 'package:flutter_pecha/features/onboarding/presentation/widgets/onboarding_choice_scaffold.dart';
import 'package:flutter_pecha/features/onboarding/presentation/widgets/onboarding_live_event_card.dart';

/// Shown when an event's link arrives after onboarding has started: the
/// person may be choosing another event by then. Pops with true to join the
/// link's event.
class OnboardingInviteSheet extends StatelessWidget {
  const OnboardingInviteSheet({
    super.key,
    required this.event,
    required this.title,
    required this.isLive,
  });

  final GroupEvent event;

  /// The event's title in the language of the app.
  final String title;
  final bool isLive;

  static Future<bool?> show(
    BuildContext context, {
    required GroupEvent event,
    required String title,
    required bool isLive,
  }) => showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder:
        (_) =>
            OnboardingInviteSheet(event: event, title: title, isLive: isLive),
  );

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 10),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              l10n.onboarding_invited_title,
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.bold,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 4),
            Text(
              l10n.onboarding_invited_subtitle,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurface.withValues(alpha: 0.7),
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 20),
            OnboardingLiveEventCard(
              event: event,
              title: title,
              isLive: isLive,
              showCaret: false,
            ),
            const SizedBox(height: 24),
            SizedBox(
              width: double.infinity,
              height: 54,
              child: ElevatedButton(
                onPressed: () => Navigator.of(context).pop(true),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.brandblue,
                  foregroundColor: Colors.white,
                  elevation: 0,
                  shape: const StadiumBorder(),
                ),
                child: Text(
                  l10n.join,
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w600,
                    height: 22 / 18,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 8),
            OnboardingTextButton(
              label: l10n.onboarding_choose_another_event,
              onPressed: () => Navigator.of(context).pop(false),
            ),
          ],
        ),
      ),
    );
  }
}
