import 'package:flutter/material.dart';
import 'package:flutter_pecha/core/constants/app_assets.dart';
import 'package:flutter_pecha/core/extensions/context_ext.dart';
import 'package:flutter_pecha/core/theme/app_colors.dart';
import 'package:flutter_pecha/core/utils/app_logger.dart';
import 'package:flutter_pecha/core/widgets/destructive_confirmation_dialog.dart';
import 'package:flutter_pecha/features/connect/presentation/providers/connect_providers.dart';
import 'package:flutter_pecha/features/connect/presentation/providers/connect_space_providers.dart';
import 'package:flutter_pecha/features/group_profile/domain/entities/group_member_role.dart';
import 'package:flutter_pecha/features/group_profile/domain/entities/group_profile.dart';
import 'package:flutter_pecha/features/group_profile/presentation/providers/group_notification_preferences_provider.dart';
import 'package:flutter_pecha/features/group_profile/presentation/providers/group_post_providers.dart';
import 'package:flutter_pecha/features/group_profile/presentation/providers/group_profile_providers.dart';
import 'package:flutter_pecha/features/notifications/presentation/providers/notification_provider.dart';
import 'package:flutter_pecha/features/space_create/presentation/providers/space_create_providers.dart';
import 'package:flutter_pecha/features/space_create/presentation/screens/edit_space_screen.dart';
import 'package:flutter_pecha/features/space_create/presentation/widgets/space_form_fields.dart';
import 'package:flutter_pecha/features/space_create/presentation/widgets/space_form_widgets.dart';
import 'package:flutter_pecha/features/space_create/presentation/utils/space_admin_analytics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

final _logger = AppLogger('SpaceSettingsScreen');

/// "Group settings" (Figma 05), behind the space page's gear for owners and
/// admins: edit the details, the member's own push toggles, and the way out.
///
/// The owner deletes the space; an admin can only leave it. The backend
/// holds the same line: only the owner may `DELETE /spaces/{id}`.
class SpaceSettingsScreen extends ConsumerWidget {
  const SpaceSettingsScreen({
    super.key,
    required this.profile,
    required this.followKey,
  });

  final GroupProfile profile;
  final GroupFollowKey followKey;

  static Future<void> open(
    BuildContext context, {
    required GroupProfile profile,
    required GroupFollowKey followKey,
  }) {
    return Navigator.of(context, rootNavigator: true).push<void>(
      MaterialPageRoute(
        settings: const RouteSettings(name: 'space-settings'),
        builder:
            (_) => SpaceSettingsScreen(profile: profile, followKey: followKey),
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final colors = SpaceFormColors.of(context);
    final role =
        ref.watch(groupMyPermissionProvider(profile.id)).valueOrNull?.role;
    final isOwner = GroupMemberRole.isOwner(role);
    // An admin added from Studio, or one who left, can still manage the
    // space, but has no push settings to change and nothing to leave.
    final joined = lastConfirmedGroupMembership(
      ref.watch(groupFollowProvider(followKey)),
    );
    // A Page's followers have no per-space push settings on the backend.
    final showNotifications = joined && !profile.groupType.isPage;

    return Scaffold(
      backgroundColor: colors.surface,
      body: SafeArea(
        child: Column(
          children: [
            SpaceTopBar(
              title: l10n.space_settings_title,
              onBack: () => Navigator.of(context).pop(),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.all(20),
                children: [
                  _Caption(l10n.space_settings_profile),
                  const SizedBox(height: 10),
                  _Card(
                    children: [
                      _NavRow(
                        icon: AppAssets.pencilSimple,
                        title: l10n.space_settings_edit_details,
                        subtitle: l10n.space_settings_edit_details_subtitle,
                        onTap:
                            () => EditSpaceScreen.open(
                              context,
                              spaceId: profile.id,
                            ),
                      ),
                    ],
                  ),
                  if (showNotifications) ...[
                    const SizedBox(height: 20),
                    _Caption(l10n.space_settings_notifications.toUpperCase()),
                    const SizedBox(height: 10),
                    _NotificationToggles(groupId: profile.id),
                  ],
                  if (role != null && (isOwner || joined)) ...[
                    const SizedBox(height: 20),
                    _Card(
                      children: [
                        if (isOwner)
                          _NavRow(
                            icon: AppAssets.trash,
                            title: l10n.space_settings_delete,
                            color: AppColors.error,
                            onTap: () => _confirmDelete(context, ref),
                          )
                        else
                          _NavRow(
                            icon: AppAssets.signOut,
                            title: l10n.group_leave_space,
                            color: AppColors.error,
                            onTap: () => _confirmLeave(context, ref),
                          ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _confirmDelete(BuildContext context, WidgetRef ref) async {
    final l10n = context.l10n;
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context, rootNavigator: true);
    final analytics = ref.read(spaceAdminAnalyticsProvider);

    final deleted = await showDestructiveConfirmationDialog(
      context,
      title: l10n.space_settings_delete_confirm_title,
      message: l10n.space_settings_delete_confirm_message,
      confirmLabel: l10n.space_settings_delete,
      onConfirmed: () async {
        try {
          await ref
              .read(spaceCreateRemoteDatasourceProvider)
              .deleteSpace(profile.id);
          return true;
        } catch (e) {
          _logger.error('Deleting the space failed', e);
          return false;
        }
      },
    );
    if (deleted == null) return;
    if (deleted == false) {
      messenger.showSnackBar(
        SnackBar(
          content: Text(l10n.space_settings_delete_failed),
          backgroundColor: AppColors.error,
        ),
      );
      return;
    }

    analytics.spaceDeleted(groupId: profile.id);

    // Off the Connect tab at once, before the refetch confirms it.
    ref
        .read(pendingUnjoinedGroupIdsProvider.notifier)
        .update((ids) => {...ids, profile.id});
    messenger.showSnackBar(
      SnackBar(content: Text(l10n.space_settings_deleted)),
    );
    // The space page underneath is gone too: back to the tabs, where Connect
    // opens the next joined space.
    navigator.popUntil((route) => route.isFirst);
    await refreshJoinedSpaces(ref.read);
  }

  Future<void> _confirmLeave(BuildContext context, WidgetRef ref) async {
    final l10n = context.l10n;
    final left = await showDestructiveConfirmationDialog(
      context,
      title: l10n.group_leave_space_confirm_title,
      message: l10n.group_leave_confirm_message,
      confirmLabel: l10n.group_leave_space,
      onConfirmed:
          () => ref
              .read(groupFollowProvider(followKey).notifier)
              .unfollow(connectGroup: profile),
    );
    if (!context.mounted) return;
    if (left == true) {
      // Back to the space page, which now shows it from outside.
      Navigator.of(context).pop();
      return;
    }
    if (left == false) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(l10n.group_leave_space_failed),
          backgroundColor: AppColors.error,
        ),
      );
    }
  }
}

/// "Space chat" and "Space content": the same toggles as the member sheet.
class _NotificationToggles extends ConsumerWidget {
  const _NotificationToggles({required this.groupId});

  final String groupId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final colors = SpaceFormColors.of(context);
    final prefsState = ref.watch(groupNotificationPreferencesProvider(groupId));
    final notifier = ref.read(
      groupNotificationPreferencesProvider(groupId).notifier,
    );
    // Nothing is delivered while the app's own switch is off, so the
    // toggles rest greyed out; their saved values come back with it.
    final appOn = ref.watch(
      notificationProvider.select((s) => s.notificationsOn),
    );

    ref.listen(groupNotificationPreferencesProvider(groupId), (prev, next) {
      final failure = next.lastFailure;
      if (failure == null || identical(failure, prev?.lastFailure)) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(l10n.group_notifications_update_failed),
          backgroundColor: AppColors.error,
        ),
      );
    });

    if (prefsState.loadFailure != null) {
      // Never show defaults as if they were saved choices.
      return _Card(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    l10n.group_notifications_load_failed,
                    style: TextStyle(fontSize: 14, color: colors.textSecondary),
                  ),
                ),
                TextButton(onPressed: notifier.retry, child: Text(l10n.retry)),
              ],
            ),
          ),
        ],
      );
    }

    final preferences = prefsState.preferences;
    final enabled = appOn && !prefsState.isLoading;
    return _Card(
      children: [
        _ToggleRow(
          title: l10n.group_notifications_chat,
          value: appOn && preferences.chat,
          onChanged: enabled ? notifier.setChat : null,
        ),
        _ToggleRow(
          title: l10n.group_notifications_content,
          value: appOn && preferences.content,
          onChanged: enabled ? notifier.setContent : null,
        ),
      ],
    );
  }
}

class _Caption extends StatelessWidget {
  const _Caption(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: TextStyle(
        fontSize: 13,
        height: 16 / 13,
        fontWeight: FontWeight.w600,
        letterSpacing: 0.4,
        color: SpaceFormColors.of(context).textSecondary,
      ),
    );
  }
}

/// White card, radius 16, rows separated by a hairline.
class _Card extends StatelessWidget {
  const _Card({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final colors = SpaceFormColors.of(context);
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: colors.container,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        children: [
          for (var i = 0; i < children.length; i++) ...[
            if (i > 0)
              Divider(
                height: 1,
                thickness: 1,
                indent: 16,
                endIndent: 16,
                color: colors.stroke,
              ),
            children[i],
          ],
        ],
      ),
    );
  }
}

class _NavRow extends StatelessWidget {
  const _NavRow({
    required this.icon,
    required this.title,
    required this.onTap,
    this.subtitle,
    this.color,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final Color? color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = SpaceFormColors.of(context);
    final color = this.color ?? colors.textPrimary;
    final subtitle = this.subtitle;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Row(
          children: [
            Icon(icon, size: 22, color: color),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: 16,
                      height: 20 / 16,
                      fontWeight: FontWeight.w500,
                      color: color,
                    ),
                  ),
                  if (subtitle != null) ...[
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: TextStyle(
                        fontSize: 13,
                        height: 16 / 13,
                        color: colors.textSecondary,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 8),
            Icon(AppAssets.caretRight, size: 20, color: colors.textSecondary),
          ],
        ),
      ),
    );
  }
}

class _ToggleRow extends StatelessWidget {
  const _ToggleRow({
    required this.title,
    required this.value,
    required this.onChanged,
  });

  final String title;
  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    final colors = SpaceFormColors.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Row(
        children: [
          Expanded(
            child: Text(
              title,
              style: TextStyle(
                fontSize: 16,
                height: 20 / 16,
                fontWeight: FontWeight.w500,
                color: colors.textPrimary,
              ),
            ),
          ),
          // 48 × 28 in the design.
          SizedBox(
            width: 48,
            height: 28,
            child: FittedBox(
              child: Switch(
                value: value,
                onChanged: onChanged,
                activeTrackColor: colors.primaryFill,
                activeThumbColor: colors.onPrimary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
