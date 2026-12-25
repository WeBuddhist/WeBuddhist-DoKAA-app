import 'package:flutter/material.dart';
import 'package:flutter_pecha/core/extensions/context_ext.dart';
import 'package:flutter_pecha/core/theme/app_colors.dart';
import 'package:flutter_pecha/core/widgets/error_state_widget.dart';
import 'package:flutter_pecha/features/connect/presentation/providers/connect_space_providers.dart';
import 'package:flutter_pecha/features/group_profile/presentation/screens/group_profile_screen.dart';
import 'package:flutter_pecha/features/group_profile/presentation/utils/group_analytics.dart';
import 'package:flutter_pecha/features/group_profile/presentation/widgets/group_profile_skeleton.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The Connect tab of an app with one official space (`Brand.featureOfficialSpace`):
/// that space's own page for everyone, joined or not, with no list of spaces
/// to search or switch between and no way to create one.
class ConnectOfficialSpaceView extends ConsumerWidget {
  const ConnectOfficialSpaceView({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final official = ref.watch(officialSpaceIdProvider);
    final lastSpace = ref.watch(connectLastSpaceProvider);

    // Remembered, so later visits open at once and also work offline.
    ref.listen(officialSpaceIdProvider, (_, next) {
      final id = next.valueOrNull;
      if (id != null) ref.read(connectLastSpaceProvider.notifier).select(id);
    });

    final spaceId =
        official.hasValue ? official.requireValue : lastSpace.spaceId;
    if (spaceId != null) {
      return GroupProfileScreen(
        key: ValueKey(spaceId),
        groupId: spaceId,
        // A tab has nowhere to go back to; the slot keeps the title centred.
        leading: const SizedBox(width: 48, height: 48),
        analyticsSource: GroupViewSource.connectTab,
      );
    }

    if (official.isLoading || !lastSpace.loaded) {
      return const GroupProfileSkeleton();
    }

    if (official.hasError) {
      return ErrorStateWidget(
        error: official.error!,
        onRetry: () => ref.invalidate(officialSpaceIdProvider),
      );
    }

    // No space is published for this app yet.
    return RefreshIndicator(
      onRefresh: () => ref.refresh(officialSpaceIdProvider.future),
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          SliverFillRemaining(
            hasScrollBody: false,
            child: Center(
              child: Text(
                context.l10n.connect_my_empty_feed_title,
                textAlign: TextAlign.center,
                style: const TextStyle(color: AppColors.textSecondary),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
