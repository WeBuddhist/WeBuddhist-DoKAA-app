import 'package:flutter/material.dart';
import 'package:flutter_pecha/core/extensions/context_ext.dart';
import 'package:flutter_pecha/core/theme/app_colors.dart';
import 'package:flutter_pecha/features/auth/presentation/providers/state_providers.dart';
import 'package:flutter_pecha/features/auth/presentation/widgets/login_drawer.dart';
import 'package:flutter_pecha/features/more/presentation/utils/me_analytics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Under the profile of a guest account: signing in keeps what they did.
/// Nothing for a full account.
class MeLogInButton extends ConsumerWidget {
  const MeLogInButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isGuest = ref.watch(
      authProvider.select((auth) => auth.isGuestAccount),
    );
    if (!isGuest) return const SizedBox.shrink();

    final l10n = context.l10n;
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          FilledButton(
            onPressed: () {
              ref.read(meAnalyticsProvider).itemTapped(MeItem.logIn);
              LoginDrawer.show(
                context,
                ref,
                useRootNavigator: true,
                feature: 'me_log_in',
              );
            },
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.brandblue,
              foregroundColor: Colors.white,
              minimumSize: const Size.fromHeight(48),
              shape: const StadiumBorder(),
              textStyle: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
            child: Text(
              l10n.onboarding_log_in,
              strutStyle: context.tibetanStrutStyle(16, compact: true),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            l10n.me_guest_subtitle,
            textAlign: TextAlign.center,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurface.withValues(alpha: 0.7),
            ),
          ),
        ],
      ),
    );
  }
}
