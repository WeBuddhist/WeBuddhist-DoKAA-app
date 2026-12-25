import 'package:flutter/material.dart';
import 'package:flutter_pecha/core/analytics/share_analytics.dart';
import 'package:flutter_pecha/core/constants/app_assets.dart';
import 'package:flutter_pecha/core/extensions/context_ext.dart';
import 'package:flutter_pecha/core/services/share_count/share_counts_provider.dart';
import 'package:flutter_pecha/core/theme/app_colors.dart';
import 'package:flutter_pecha/features/auth/presentation/providers/state_providers.dart';
import 'package:flutter_pecha/features/auth/presentation/widgets/login_drawer.dart';
import 'package:flutter_pecha/features/home/presentation/providers/verse_of_day_engagement_providers.dart';
import 'package:flutter_pecha/features/home/presentation/widgets/verse_likers_sheet.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Like and comment on the left of the verse card, share on the right.
class VerseOfDayEngagementBar extends ConsumerStatefulWidget {
  const VerseOfDayEngagementBar({
    super.key,
    required this.verseId,
    required this.onCommentTap,
    required this.trailing,
    required this.onShareCountTap,
    this.foregroundColor,
    this.trailingAtEnd = true,
  });

  final String verseId;
  final VoidCallback onCommentTap;
  final Widget trailing;

  /// Runs on a tap on the share count, as [trailing] does on its icon.
  final VoidCallback onShareCountTap;

  /// Icon and count colour; the theme's secondary text colour when null.
  /// A liked heart stays red either way.
  final Color? foregroundColor;

  /// Pushes [trailing] to the far right; when false it follows the comment
  /// button.
  final bool trailingAtEnd;

  @override
  ConsumerState<VerseOfDayEngagementBar> createState() =>
      _VerseOfDayEngagementBarState();
}

class _VerseOfDayEngagementBarState
    extends ConsumerState<VerseOfDayEngagementBar> {
  String get verseId => widget.verseId;

  @override
  void initState() {
    super.initState();
    _loadShareCount();
  }

  @override
  void didUpdateWidget(VerseOfDayEngagementBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.verseId != widget.verseId) _loadShareCount();
  }

  void _loadShareCount() {
    ref.read(shareCountsProvider.notifier).load(ShareSurface.verse, verseId);
  }

  Future<void> _toggleLike() async {
    final authState = ref.read(authProvider);
    if (authState.mustLogInToLike) {
      LoginDrawer.show(context, ref, feature: 'verse_like');
      return;
    }

    final error =
        await ref.read(verseOfDayLikesProvider(verseId).notifier).toggle();
    if (error == null || !mounted) return;

    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(context.l10n.verse_like_failed)));
  }

  void _showLikers() {
    final authState = ref.read(authProvider);
    if (authState.isGuest || !authState.isLoggedIn) {
      LoginDrawer.show(context, ref, feature: 'verse_likers');
      return;
    }

    VerseLikersSheet.show(context, verseId: verseId);
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final defaultColor =
        widget.foregroundColor ??
        (isDark ? AppColors.textSecondaryDark : AppColors.textSecondary);
    final likes = ref.watch(verseOfDayLikesProvider(verseId));
    // Only the count matters here, so posting or paging comments does not
    // rebuild the bar.
    final commentCount = ref.watch(
      verseOfDayCommentsProvider(verseId).select(
        (state) => state.hasLoaded && state.total > 0 ? state.total : null,
      ),
    );
    final likeCount =
        likes.isLoaded && likes.likeCount > 0 ? likes.likeCount : null;

    final shareCount = watchShareCount(ref, ShareSurface.verse, verseId);

    return Row(
      children: [
        _ActionButton(
          icon: likes.likedByMe ? AppAssets.heartFill : AppAssets.heart,
          iconColor: likes.likedByMe ? AppColors.error : defaultColor,
          countColor: defaultColor,
          count: likeCount,
          onTap: _toggleLike,
          onCountTap: _showLikers,
        ),
        // Inline share (the image card) packs the buttons tighter.
        SizedBox(width: widget.trailingAtEnd ? 16 : 4),
        _ActionButton(
          icon: AppAssets.chatCircle,
          iconColor: defaultColor,
          countColor: defaultColor,
          count: commentCount,
          onTap: widget.onCommentTap,
        ),
        if (widget.trailingAtEnd) const Spacer() else const SizedBox(width: 4),
        widget.trailing,
        InkWell(
          onTap: shareCount == null ? null : widget.onShareCountTap,
          borderRadius: BorderRadius.circular(20),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: _CountLabel(count: shareCount, color: defaultColor),
          ),
        ),
      ],
    );
  }
}

class _ActionButton extends StatelessWidget {
  const _ActionButton({
    required this.icon,
    required this.iconColor,
    required this.countColor,
    required this.count,
    required this.onTap,
    this.onCountTap,
  });

  final IconData icon;
  final Color iconColor;
  final Color countColor;
  final int? count;
  final VoidCallback onTap;

  /// When set, the count gets its own tap target beside the icon.
  final VoidCallback? onCountTap;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(20);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        InkWell(
          onTap: onTap,
          borderRadius: radius,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(4, 4, 2, 4),
            child: Icon(icon, size: 22, color: iconColor),
          ),
        ),
        InkWell(
          onTap: count == null ? null : (onCountTap ?? onTap),
          borderRadius: radius,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(4, 4, 4, 4),
            child: _CountLabel(count: count, color: countColor),
          ),
        ),
      ],
    );
  }
}

/// A count in a slot that stays put while the count is absent.
class _CountLabel extends StatelessWidget {
  const _CountLabel({required this.count, required this.color});

  final int? count;
  final Color color;

  /// Kept even while the count is still loading or zero, so Comment and
  /// Share do not slide when the number appears. Larger counts grow the
  /// slot on one line instead of wrapping.
  static const _minCountWidth = 24.0;

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints: const BoxConstraints(minWidth: _minCountWidth),
      child:
          count == null
              ? null
              : Align(
                alignment: Alignment.centerLeft,
                child: Transform.translate(
                  offset: const Offset(0, 1),
                  child: Text(
                    '$count',
                    maxLines: 1,
                    softWrap: false,
                    style: TextStyle(
                      color: color,
                      fontSize: 14,
                      fontWeight: FontWeight.w500,
                      height: 1,
                      leadingDistribution: TextLeadingDistribution.even,
                    ),
                  ),
                ),
              ),
    );
  }
}
