import 'package:flutter/material.dart';
import 'package:flutter_pecha/core/constants/app_assets.dart';
import 'package:flutter_pecha/core/extensions/context_ext.dart';
import 'package:flutter_pecha/core/l10n/intl_format_locale.dart';
import 'package:flutter_pecha/core/theme/app_colors.dart';
import 'package:flutter_pecha/core/widgets/verified_tick.dart';
import 'package:flutter_pecha/core/widgets/cached_network_image_widget.dart';
import 'package:flutter_pecha/core/widgets/responsive_cover_image.dart';
import 'package:flutter_pecha/features/connect/presentation/utils/connect_event_filter_utils.dart';
import 'package:flutter_pecha/features/group_profile/domain/entities/group_event.dart';
import 'package:intl/intl.dart';

/// An event on the first onboarding page (Figma "EventCard"): cover, space,
/// title, dates (with "Live now" while it is), where it happens, and a caret.
class OnboardingLiveEventCard extends StatelessWidget {
  const OnboardingLiveEventCard({
    super.key,
    required this.event,
    required this.title,
    required this.isLive,
    this.onTap,
    this.showCaret = true,
  });

  final GroupEvent event;

  /// The event's title in the language of the app.
  final String title;
  final bool isLive;

  /// Null leaves the card without a tap.
  final VoidCallback? onTap;

  /// False where the card is shown on its own, not to be tapped.
  final bool showCaret;

  static const _imageSize = 90.0;

  /// Figma text-color/primary-text and text-color/secondary.
  static const _primaryText = Color(0xFF1B1B1B);
  static const _secondaryText = Color(0xFF4E4E4E);

  /// Figma event state chips: webuddhist-golden/mg-700 on a 10% amber, and
  /// action-positive/mapp-900 on a 10% green.
  static const _placeText = Color(0xFF774E0E);
  static const _placeFill = Color(0x1ADC8600);
  static const _onlineText = Color(0xFF145014);
  static const _onlineFill = Color(0x1A145014);

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final onSurface = Theme.of(context).colorScheme.onSurface;
    final primary = isDark ? onSurface : _primaryText;
    final secondary =
        isDark ? onSurface.withValues(alpha: 0.6) : _secondaryText;
    final title =
        this.title.isNotEmpty
            ? this.title
            : context.l10n.connect_event_fallback_title;
    final groupName = event.groupName?.trim() ?? '';
    final dates = formatDates(context, event);
    final when = [
      if (dates != null) dates,
      if (isLive) context.l10n.onboarding_live_events_live_now,
    ].join(' · ');
    final chips = _buildChips(context, isDark);

    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: SizedBox.square(
                  dimension: _imageSize,
                  child:
                      event.image != null && !event.image!.isEmpty
                          ? ResponsiveCoverImage(
                            image: event.image,
                            fit: BoxFit.cover,
                          )
                          : ColoredBox(
                            color:
                                isDark
                                    ? AppColors.surfaceVariantDark
                                    : AppColors.grey100,
                            child: Icon(
                              AppAssets.calendarDots,
                              size: 28,
                              color:
                                  isDark
                                      ? AppColors.grey500
                                      : AppColors.grey600,
                            ),
                          ),
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (groupName.isNotEmpty) ...[
                      _buildGroupRow(groupName, primary, isDark),
                      const SizedBox(height: 4),
                    ],
                    Text(
                      title,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        height: 18 / 14,
                        color: primary,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    if (when.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        when,
                        style: TextStyle(
                          fontSize: 14,
                          height: 18 / 14,
                          color: secondary,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                    if (chips.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Wrap(spacing: 4, runSpacing: 4, children: chips),
                    ],
                  ],
                ),
              ),
              if (showCaret) ...[
                const SizedBox(width: 16),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 7),
                  child: Icon(AppAssets.caretRight, size: 24, color: primary),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildGroupRow(String groupName, Color color, bool isDark) {
    final avatarUrl = event.groupAvatarUrl;
    final fallback = ColoredBox(
      color: isDark ? AppColors.surfaceVariantDark : AppColors.grey100,
      child: Icon(
        AppAssets.usersThree,
        size: 10,
        color: isDark ? AppColors.grey500 : AppColors.grey600,
      ),
    );
    return Row(
      children: [
        ClipOval(
          child: SizedBox.square(
            dimension: 16,
            child:
                avatarUrl != null && avatarUrl.isNotEmpty
                    ? CachedNetworkImageWidget(
                      imageUrl: avatarUrl,
                      width: 16,
                      height: 16,
                      fit: BoxFit.cover,
                      errorWidget: fallback,
                    )
                    : fallback,
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: SpaceNameWithTick(
            name: groupName,
            isVerified: event.groupIsVerified,
            style: TextStyle(fontSize: 12, height: 16 / 12, color: color),
            tickSize: 13,
          ),
        ),
      ],
    );
  }

  List<Widget> _buildChips(BuildContext context, bool isDark) {
    final place = event.location?.name.trim() ?? '';
    final isOnline = isGroupEventOnline(event);
    final showOnline = isOnline || isGroupEventHybrid(event);
    return [
      if (!isOnline && place.isNotEmpty)
        _Chip(
          icon: AppAssets.mapPin,
          label: place,
          color: isDark ? AppColors.eventInPersonChipDark : _placeText,
          fill: _placeFill,
        ),
      if (showOnline)
        _Chip(
          icon: AppAssets.videoCamera,
          label: context.l10n.connect_online,
          color: isDark ? AppColors.eventOnlineChipDark : _onlineText,
          fill:
              isDark
                  ? AppColors.eventOnlineChipDark.withValues(alpha: 0.14)
                  : _onlineFill,
        ),
    ];
  }

  /// "2 – 13 Dec" within a month, "28 Nov – 3 Dec" across months,
  /// "28 Dec 2026 – 3 Jan 2027" across years, "5 Dec" for one day. A
  /// repeating event shows the day of its current session. Null without
  /// dates.
  static String? formatDates(BuildContext context, GroupEvent event) {
    final locale = intlFormatLocaleOf(context);
    final start =
        (event.isRecurring
                ? event.occurrenceDate ?? event.startDate
                : event.startDate)
            ?.toLocal();
    if (start == null) return null;
    final end = event.isRecurring ? null : event.endDate?.toLocal();
    if (end == null || DateUtils.isSameDay(start, end)) {
      return DateFormat('d MMM', locale).format(start);
    }
    if (start.year != end.year) {
      final full = DateFormat('d MMM y', locale);
      return '${full.format(start)} – ${full.format(end)}';
    }
    if (start.month != end.month) {
      final dayMonth = DateFormat('d MMM', locale);
      return '${dayMonth.format(start)} – ${dayMonth.format(end)}';
    }
    return '${DateFormat('d', locale).format(start)} – '
        '${DateFormat('d MMM', locale).format(end)}';
  }
}

class _Chip extends StatelessWidget {
  const _Chip({
    required this.icon,
    required this.label,
    required this.color,
    required this.fill,
  });

  final IconData icon;
  final String label;
  final Color color;
  final Color fill;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
      decoration: BoxDecoration(
        color: fill,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 12, color: color),
          const SizedBox(width: 4),
          Flexible(
            child: Text(
              label,
              style: TextStyle(fontSize: 12, height: 16 / 12, color: color),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }
}
