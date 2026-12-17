import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_pecha/core/analytics/track_first_value.dart';
import 'package:flutter_pecha/core/config/router/app_routes.dart';
import 'package:flutter_pecha/core/constants/app_assets.dart';
import 'package:flutter_pecha/core/extensions/context_ext.dart';
import 'package:flutter_pecha/core/theme/app_colors.dart';
import 'package:flutter_pecha/core/widgets/verified_tick.dart';
import 'package:flutter_pecha/features/auth/presentation/providers/state_providers.dart';
import 'package:flutter_pecha/features/auth/presentation/widgets/login_drawer.dart';
import 'package:flutter_pecha/features/connect/presentation/providers/connect_space_providers.dart';
import 'package:flutter_pecha/features/group_chat/domain/prayer_room_scope.dart';
import 'package:flutter_pecha/features/group_chat/presentation/widgets/prayer_requests_sheet.dart';
import 'package:flutter_pecha/features/group_profile/domain/entities/group_profile.dart';
import 'package:flutter_pecha/features/group_profile/presentation/providers/group_post_providers.dart';
import 'package:flutter_pecha/features/group_profile/presentation/providers/group_profile_providers.dart';
import 'package:flutter_pecha/features/group_profile/presentation/utils/group_analytics.dart';
import 'package:flutter_pecha/features/group_profile/presentation/utils/group_member_menu.dart';
import 'package:flutter_pecha/features/group_profile/presentation/widgets/group_notification_settings_drawer.dart';
import 'package:flutter_pecha/features/group_profile/presentation/widgets/group_profile_body.dart';
import 'package:flutter_pecha/features/group_profile/presentation/widgets/group_profile_skeleton.dart';
import 'package:flutter_pecha/features/group_profile/presentation/widgets/group_space_room_buttons.dart';
import 'package:flutter_pecha/features/space_create/presentation/screens/space_settings_screen.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter_pecha/core/widgets/screen_cache_builder.dart';

class GroupProfileScreen extends ConsumerStatefulWidget {
  final String groupId;

  /// Opens the prayer-request sheet once the page is on screen. Set from a
  /// prayer-request notification tap.
  final bool openPrayerRequests;

  /// Replaces the back arrow, e.g. the Connect tab's spaces menu.
  final Widget? leading;

  /// Carried as `source` on `group_viewed`; see [GroupViewSource].
  final String? analyticsSource;

  /// Opens scrolled past the header; see [GroupProfileBody.startCollapsed].
  final bool startCollapsed;

  /// Opens on the Learn tab with this reel marked; see
  /// [GroupProfileBody.justWatchedReelId].
  final String? justWatchedReelId;

  const GroupProfileScreen({
    super.key,
    required this.groupId,
    this.openPrayerRequests = false,
    this.leading,
    this.analyticsSource,
    this.startCollapsed = false,
    this.justWatchedReelId,
  });

  @override
  ConsumerState<GroupProfileScreen> createState() => _GroupProfileScreenState();
}

class _GroupProfileScreenState extends ConsumerState<GroupProfileScreen> {
  bool _didOpenPrayerRequests = false;

  @override
  void initState() {
    super.initState();
    // Orders "Your spaces": last opened on top, from wherever it was opened.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ref.read(connectRecentSpacesProvider.notifier).markOpened(widget.groupId);
    });
    if (!widget.openPrayerRequests) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _didOpenPrayerRequests) return;
      _didOpenPrayerRequests = true;
      // `/home` is guest-accessible, so the query alone is no proof of login.
      final authState = ref.read(authProvider);
      if (authState.isGuest || !authState.isLoggedIn) {
        LoginDrawer.show(context, ref, feature: 'group_open');
        return;
      }
      unawaited(
        PrayerRequestsSheet.show(
          context,
          scope: PrayerRoomScope.group(widget.groupId),
          source: 'link',
        ),
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final groupId = widget.groupId;
    final profileAsync = ref.watch(groupProfileProvider(groupId));
    final isDark = Theme.of(context).brightness == Brightness.dark;

    final profileTitle = profileAsync.maybeWhen(
      data: (either) => either.fold((_) => null, (profile) => profile.title),
      orElse: () => null,
    );
    final loadedProfile = profileAsync.valueOrNull?.fold(
      (_) => null,
      (profile) => profile,
    );

    final scaffold = Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            _buildAppBar(context, groupId, profileTitle, loadedProfile, isDark),
            Expanded(
              child: ScreenCacheBuilder<GroupProfile>(
                value: profileAsync,
                skeleton: const GroupProfileSkeleton(),
                onRetry: () => ref.invalidate(groupProfileProvider(groupId)),
                data: (profile) => GroupProfileBody(
                  profile: profile,
                  isDark: isDark,
                  startCollapsed: widget.startCollapsed,
                  justWatchedReelId: widget.justWatchedReelId,
                ),
              ),
            ),
          ],
        ),
      ),
    );

    return TrackFirstValue<GroupProfile>(
      value: loadedProfile,
      onFirstValue: (profile) => ref
          .read(groupAnalyticsProvider)
          .groupViewed(
            groupId: groupId,
            groupType: profile.groupType,
            source: widget.analyticsSource,
          ),
      child: scaffold,
    );
  }

  Widget _buildAppBar(
    BuildContext context,
    String groupId,
    String? title,
    GroupProfile? profile,
    bool isDark,
  ) {
    final showTitle = ref.watch(
      groupProfileAppBarTitleVisibleProvider(groupId),
    );
    final resolvedTitle = title?.trim() ?? '';
    final hasTitle = resolvedTitle.isNotEmpty;
    final titleColor = isDark
        ? AppColors.textPrimaryDark
        : AppColors.textPrimary;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8.0, vertical: 4.0),
      child: SizedBox(
        height: 48,
        // Keeps the fading title centred however wide the trailing actions
        // are.
        child: NavigationToolbar(
          leading:
              widget.leading ??
              IconButton(
                icon: const Icon(AppAssets.arrowLeft),
                onPressed: () {
                  if (context.canPop()) {
                    context.pop();
                  } else {
                    context.go(AppRoutes.home);
                  }
                },
              ),
          middle: AnimatedOpacity(
            opacity: showTitle && hasTitle ? 1 : 0,
            duration: const Duration(milliseconds: 150),
            child: SpaceNameWithTick(
              name: resolvedTitle,
              isVerified: profile?.isVerified ?? false,
              textAlign: TextAlign.center,
              mainAxisAlignment: MainAxisAlignment.center,
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w600,
                color: titleColor,
              ),
            ),
          ),
          trailing: profile == null
              ? const SizedBox(width: 48, height: 48)
              // A Page has no Invite row, so its ⋮ stays up here.
              : profile.groupType.isPage
              ? _MemberMenuButton(profile: profile)
              : GroupSpaceRoomButtons(profile: profile),
          middleSpacing: 8,
        ),
      ),
    );
  }
}

/// The ⋮ that opens the member sheet, shown only to a confirmed member or
/// Page follower. Otherwise an empty slot of the same size keeps the fading
/// title where it is.
class _MemberMenuButton extends ConsumerWidget {
  final GroupProfile profile;

  const _MemberMenuButton({required this.profile});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final followKey = GroupFollowKey(
      groupId: profile.id,
      groupType: profile.groupType,
    );
    final followState = ref.watch(groupFollowProvider(followKey));
    final auth = ref.watch(authProvider);
    final shows = showsGroupMemberMenu(
      followState: followState,
      signedIn: auth.isLoggedIn && !auth.isGuest,
    );
    // Owners and admins get the gear to Group settings here too, as on the
    // page itself, so the collapsed bar never offers an owner "Leave".
    final isAdmin =
        ref
            .watch(groupMyPermissionProvider(profile.id))
            .valueOrNull
            ?.isGroupAdmin ??
        false;
    if (isAdmin) {
      return IconButton(
        icon: const Icon(AppAssets.settings),
        tooltip: context.l10n.space_settings_title,
        onPressed: followState is GroupFollowLoading
            ? null
            : () => SpaceSettingsScreen.open(
                context,
                profile: profile,
                followKey: followKey,
              ),
      );
    }
    if (!shows) return const SizedBox(width: 48, height: 48);

    return IconButton(
      icon: const Icon(AppAssets.dotsThreeVertical),
      tooltip: MaterialLocalizations.of(context).showMenuTooltip,
      // Not while a join or leave is still in flight.
      onPressed: followState is GroupFollowLoading
          ? null
          : () => openGroupMemberMenu(context, profile, followKey: followKey),
    );
  }
}
