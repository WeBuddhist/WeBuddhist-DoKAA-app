import 'package:flutter/material.dart';
import 'package:flutter_pecha/core/brand/brand.dart';
import 'package:flutter_pecha/core/config/router/app_routes.dart';
import 'package:flutter_pecha/core/constants/app_assets.dart';
import 'package:flutter_pecha/core/extensions/context_ext.dart';
import 'package:flutter_pecha/features/mala/presentation/utils/mala_analytics.dart';
import 'package:flutter_pecha/features/more/domain/entities/practice_day.dart';
import 'package:flutter_pecha/features/more/domain/entities/user_stats.dart';
import 'package:flutter_pecha/features/more/presentation/my_practice_screen.dart';
import 'package:flutter_pecha/features/more/presentation/utils/me_analytics.dart';
import 'package:flutter_pecha/features/more/presentation/utils/practice_format.dart';
import 'package:flutter_pecha/features/more/presentation/widgets/accumulation_sheet.dart';
import 'package:flutter_pecha/features/more/presentation/widgets/me_card.dart';
import 'package:flutter_pecha/features/more/presentation/widgets/me_streak_card.dart';
import 'package:flutter_pecha/features/more/presentation/widgets/practice_days_sheet.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

/// "My practice" on the Me page: the streak with this month, then what was
/// counted in all, or ways to start when nothing was.
class MePracticeSection extends ConsumerWidget {
  const MePracticeSection({
    super.key,
    required this.stats,
    required this.days,
    required this.today,
    this.onPracticeClosed,
  });

  final UserStats stats;
  final PracticeDays? days;
  final DateTime today;

  /// Called when a mala or timer opened from here closes.
  final VoidCallback? onPracticeClosed;

  bool get _hasTotals =>
      stats.totalAccumulated > 0 ||
      stats.totalTimer > 0 ||
      stats.recitationsCompleted > 0 ||
      stats.totalPracticeDays > 0;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final textTheme = Theme.of(context).textTheme;
    void trackTap(MeItem item) =>
        ref.read(meAnalyticsProvider).itemTapped(item);
    void openMyPractice(MeItem from) {
      trackTap(from);
      MyPracticeScreen.open(context);
    }

    final rows =
        _hasTotals
            ? _totals(context, trackTap, openMyPractice)
            : _starts(context, trackTap);

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44),
            child: MeSpread(
              label: Semantics(
                header: true,
                child: Text(
                  l10n.me_my_practice,
                  strutStyle: context.tibetanStrutStyle(20, compact: true),
                  style: meTextStyle(
                    context,
                    textTheme.titleLarge,
                    size: 20,
                    weight: FontWeight.w600,
                  ),
                ),
              ),
              // Nothing to see all of on a first day.
              value:
                  _hasTotals || stats.activeDays > 1
                      ? Transform.translate(
                        offset: const Offset(12, 0),
                        child: TextButton(
                          style: TextButton.styleFrom(
                            minimumSize: const Size(44, 44),
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                            foregroundColor:
                                Theme.of(context).colorScheme.onSurface,
                          ),
                          onPressed: () => openMyPractice(MeItem.myPractice),
                          child: Text(
                            l10n.see_all,
                            strutStyle: context.tibetanStrutStyle(
                              13,
                              compact: true,
                            ),
                            style: meTextStyle(
                              context,
                              textTheme.bodyMedium,
                              size: 13,
                              weight: FontWeight.w500,
                            ),
                          ),
                        ),
                      )
                      : const SizedBox(height: 44),
            ),
          ),
          MeStreakCard(
            stats: stats,
            days: days,
            today: today,
            onTap: () => openMyPractice(MeItem.streak),
          ),
          if (rows.isNotEmpty) ...[
            const SizedBox(height: 12),
            MeRowsCard(rows: rows),
          ],
        ],
      ),
    );
  }

  List<Widget> _totals(
    BuildContext context,
    void Function(MeItem item) trackTap,
    void Function(MeItem from) openMyPractice,
  ) {
    final l10n = context.l10n;
    return [
      if (stats.totalAccumulated > 0)
        MeRow(
          label: l10n.me_mantras_counted,
          value: formatPracticeCount(context, stats.totalAccumulated),
          boldValue: true,
          onTap: () {
            trackTap(MeItem.accumulation);
            showAccumulationSheet(
              context,
              formattedTotal: formatPracticeCount(
                context,
                stats.totalAccumulated,
              ),
            );
          },
        ),
      if (stats.totalTimer > 0)
        MeRow(
          label: l10n.me_meditation_time,
          value: formatPracticeTime(context, stats.totalTimer),
          boldValue: true,
          onTap: () => openMyPractice(MeItem.meditationTime),
        ),
      if (stats.recitationsCompleted > 0)
        MeRow(
          label: l10n.me_recitations_finished,
          value: formatPracticeCount(context, stats.recitationsCompleted),
          boldValue: true,
          onTap: () => openMyPractice(MeItem.recitations),
        ),
      if (stats.totalPracticeDays > 0)
        MeRow(
          label: l10n.me_plan_days_completed,
          value: formatPracticeCount(context, stats.totalPracticeDays),
          boldValue: true,
          onTap: () {
            trackTap(MeItem.practiceDays);
            showPracticeDaysSheet(context, totalDays: stats.totalPracticeDays);
          },
        ),
    ];
  }

  List<Widget> _starts(
    BuildContext context,
    void Function(MeItem item) trackTap,
  ) {
    final l10n = context.l10n;
    final iconColor = Theme.of(context).colorScheme.onSurface;
    return [
      if (Brand.featureMala)
        MeRow(
          label: l10n.me_start_mala,
          leading: Image.asset(
            AppAssets.homeMalaIcon,
            width: 22,
            height: 22,
            color: iconColor,
          ),
          onTap: () async {
            trackTap(MeItem.startMala);
            await context.push(
              AppRoutes.mala,
              extra: {'source': MalaOpenSource.me},
            );
            onPracticeClosed?.call();
          },
        ),
      if (Brand.featureTimer)
        MeRow(
          label: l10n.me_start_timer,
          leading: Icon(AppAssets.homeTimer, size: 22, color: iconColor),
          onTap: () async {
            trackTap(MeItem.startTimer);
            await context.push(AppRoutes.timers);
            onPracticeClosed?.call();
          },
        ),
      if (Brand.featureConnect)
        MeRow(
          label: l10n.me_find_event,
          leading: Icon(AppAssets.calendarDots, size: 22, color: iconColor),
          onTap: () {
            trackTap(MeItem.findEvent);
            context.pushNamed('home-group-events');
          },
        ),
    ];
  }
}
