import 'package:flutter/material.dart';
import 'package:flutter_pecha/core/extensions/context_ext.dart';
import 'package:flutter_pecha/dokaa/calendar/dokaa_calendar_colors.dart';
import 'package:flutter_pecha/dokaa/calendar/dokaa_calendar_providers.dart';
import 'package:flutter_pecha/features/calendar/domain/models/moon_phase.dart';
import 'package:flutter_pecha/features/calendar/presentation/calendar_l10n_utils.dart';
import 'package:flutter_pecha/features/calendar/presentation/widgets/moon_phase_icon.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

/// A day: its Gregorian date, large lunar day, lunar month and
/// year, the moon, and the auspicious day when it is one.
class DokaaDayCard extends ConsumerWidget {
  const DokaaDayCard({super.key, required this.date, this.onTap});

  final DateTime date;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final l10n = context.l10n;
    final day = ref.watch(dokaaLunarDayProvider(date));
    final auspicious =
        ref
            .watch(dokaaMonthProvider(DateTime(date.year, date.month)))
            .auspicious[date];

    final radius = BorderRadius.circular(20);
    return Material(
      type: MaterialType.transparency,
      child: Ink(
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              DokaaCalendarColors.maroon,
              DokaaCalendarColors.maroonDeep,
            ],
          ),
          borderRadius: radius,
        ),
        child: InkWell(
          borderRadius: radius,
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        DateFormat.yMMMMEEEEd(
                          dateFormatLocale(context),
                        ).format(date),
                        strutStyle: context.tibetanStrutStyle(14),
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: DokaaCalendarColors.cream,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        lunarDayLabel(l10n, day.lunarDay),
                        strutStyle: context.tibetanStrutStyle(32),
                        style: theme.textTheme.headlineMedium?.copyWith(
                          fontSize: 32,
                          fontWeight: FontWeight.w700,
                          color: Colors.white,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        [
                          lunarMonthLabel(context, l10n, day.lunarMonth),
                          if (day.tibetanYear case final year?) '$year',
                        ].join(' · '),
                        strutStyle: context.tibetanStrutStyle(14),
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: DokaaCalendarColors.cream,
                        ),
                      ),
                      if (auspicious != null) ...[
                        const SizedBox(height: 12),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: DokaaCalendarColors.marigold,
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Text(
                            observanceLabel(l10n, auspicious),
                            strutStyle: context.tibetanStrutStyle(13),
                            style: theme.textTheme.bodySmall?.copyWith(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: DokaaCalendarColors.maroonDeep,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                MoonPhaseIcon(
                  phase: moonPhaseForLunarDay(day.lunarDay),
                  size: 72,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
