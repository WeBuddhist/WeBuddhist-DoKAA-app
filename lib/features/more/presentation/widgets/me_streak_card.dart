import 'package:flutter/material.dart';
import 'package:flutter_pecha/core/constants/app_assets.dart';
import 'package:flutter_pecha/core/extensions/context_ext.dart';
import 'package:flutter_pecha/core/l10n/intl_format_locale.dart';
import 'package:flutter_pecha/core/theme/app_colors.dart';
import 'package:flutter_pecha/features/more/domain/entities/practice_day.dart';
import 'package:flutter_pecha/features/more/domain/entities/user_stats.dart';
import 'package:flutter_pecha/features/more/presentation/widgets/me_card.dart';
import 'package:flutter_pecha/features/more/presentation/widgets/practice_month_grid.dart';
import 'package:flutter_pecha/features/more/presentation/widgets/streak_share_sheet.dart';
import 'package:intl/intl.dart';

/// The streak and this month's days, in one card.
class MeStreakCard extends StatefulWidget {
  const MeStreakCard({
    super.key,
    required this.stats,
    required this.days,
    required this.today,
    this.onTap,
  });

  final UserStats stats;

  /// This year's days, or null when they are not loaded. The month is
  /// then left out: an empty one would look like lost practice.
  final PracticeDays? days;
  final DateTime today;
  final VoidCallback? onTap;

  @override
  State<MeStreakCard> createState() => _MeStreakCardState();
}

class _MeStreakCardState extends State<MeStreakCard> {
  static const _flameColor = Color(0xFFE8630A);

  final GlobalKey _shareIconKey = GlobalKey();
  bool _isSharing = false;

  Future<void> _onShareTap() async {
    if (_isSharing) return;

    setState(() => _isSharing = true);
    await shareStreakQuote(
      context,
      streak: widget.stats.streak,
      shareOriginKey: _shareIconKey,
    );
    if (mounted) setState(() => _isSharing = false);
  }

  String _subtitle(BuildContext context) {
    final l10n = context.l10n;
    final streak = widget.stats.streak;
    if (streak.current == 1 && streak.highest <= 1) {
      return l10n.me_come_back_tomorrow;
    }
    final activeDays = widget.stats.activeDays;
    return [
      l10n.me_best_streak(streak.highest),
      // 0 from a server that doesn't send it yet.
      if (activeDays > 0) l10n.me_days_in_all(activeDays),
    ].join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final textTheme = Theme.of(context).textTheme;
    final secondary = meSecondaryTextColor(context);
    final month = widget.days?.ofMonth(widget.today);

    return MeCard(
      child: InkWell(
        onTap: widget.onTap,
        child: Padding(
          // The share button keeps its full tap area inside the card's edge.
          padding: const EdgeInsets.fromLTRB(16, 4, 4, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          // The flame's own margin would indent it.
                          Transform.translate(
                            offset: const Offset(-4, 0),
                            child: Row(
                              children: [
                                const Icon(
                                  AppAssets.flame,
                                  size: 26,
                                  color: _flameColor,
                                ),
                                const SizedBox(width: 4),
                                Expanded(
                                  child: Text(
                                    l10n.me_day_streak(
                                      widget.stats.streak.current,
                                    ),
                                    strutStyle: context.tibetanStrutStyle(
                                      22,
                                      compact: true,
                                    ),
                                    style: meTextStyle(
                                      context,
                                      textTheme.titleLarge,
                                      size: 22,
                                      weight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            _subtitle(context),
                            strutStyle: context.tibetanStrutStyle(14),
                            style: meTextStyle(
                              context,
                              textTheme.bodyMedium,
                              size: 14,
                              color: secondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  IconButton(
                    key: _shareIconKey,
                    tooltip: l10n.share,
                    onPressed: _isSharing ? null : _onShareTap,
                    icon:
                        _isSharing
                            ? const SizedBox.square(
                              dimension: 20,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: AppColors.grey600,
                              ),
                            )
                            : Icon(
                              AppAssets.share,
                              size: 22,
                              color: Theme.of(context).colorScheme.onSurface,
                            ),
                  ),
                ],
              ),
              if (month != null)
                Padding(
                  padding: const EdgeInsets.only(top: 20, right: 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      MeSpread(
                        label: Text(
                          DateFormat.LLLL(
                            intlFormatLocaleOf(context),
                          ).format(widget.today),
                          style: meTextStyle(
                            context,
                            textTheme.bodyMedium,
                            size: 14,
                            weight: FontWeight.w500,
                          ),
                        ),
                        value: Text(
                          l10n.group_event_duration_days(month.length),
                          strutStyle: context.tibetanStrutStyle(14),
                          style: meTextStyle(
                            context,
                            textTheme.bodyMedium,
                            size: 14,
                            color: secondary,
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      PracticeMonthGrid(
                        month: widget.today,
                        practiced: {for (final day in month) day.date},
                        today: widget.today,
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
