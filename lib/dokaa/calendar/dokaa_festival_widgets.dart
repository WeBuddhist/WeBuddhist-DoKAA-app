import 'package:flutter/material.dart';
import 'package:flutter_pecha/core/constants/app_assets.dart';
import 'package:flutter_pecha/core/extensions/context_ext.dart';
import 'package:flutter_pecha/core/l10n/generated/app_localizations.dart';
import 'package:flutter_pecha/dokaa/calendar/dokaa_calendar_colors.dart';
import 'package:flutter_pecha/dokaa/calendar/dokaa_festival.dart';
import 'package:flutter_pecha/features/calendar/presentation/calendar_l10n_utils.dart';
import 'package:flutter_pecha/features/group_profile/presentation/widgets/group_event_sheet.dart';
import 'package:intl/intl.dart';

String dokaaTraditionLabel(AppLocalizations l10n, DokaaTradition tradition) =>
    switch (tradition) {
      DokaaTradition.all => l10n.dokaa_tradition_all,
      DokaaTradition.gelug => l10n.dokaa_tradition_gelug,
      DokaaTradition.nyingma => l10n.dokaa_tradition_nyingma,
      DokaaTradition.kagyu => l10n.dokaa_tradition_kagyu,
    };

/// Calendar days from [from] to [to], whatever daylight saving does.
int _daysBetween(DateTime from, DateTime to) =>
    DateTime.utc(
      to.year,
      to.month,
      to.day,
    ).difference(DateTime.utc(from.year, from.month, from.day)).inDays;

/// A festival with its date, tradition, place and how soon it is. Opens its
/// description.
class DokaaFestivalCard extends StatelessWidget {
  const DokaaFestivalCard({super.key, required this.date, required this.today});

  final DokaaFestivalDate date;
  final DateTime today;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = context.l10n;
    final colors = DokaaCalendarColors.of(context);
    final locale = dateFormatLocale(context);
    final language = Localizations.localeOf(context).languageCode;
    final festival = date.festival;
    final muted = theme.colorScheme.onSurface.withValues(alpha: 0.7);
    final radius = BorderRadius.circular(16);
    // Under way counts as today; past ones get no countdown.
    final days = date.includes(today) ? 0 : _daysBetween(today, date.start);

    return Material(
      color: colors.card,
      shape: RoundedRectangleBorder(
        borderRadius: radius,
        side: BorderSide(color: colors.border),
      ),
      child: InkWell(
        borderRadius: radius,
        onTap:
            () => GroupEventSheet.show<void>(
              context,
              builder: (_) => _FestivalSheet(date: date),
            ),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              Container(
                width: 56,
                padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
                decoration: BoxDecoration(
                  color: DokaaCalendarColors.maroon,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Column(
                    children: [
                      Text(
                        DateFormat.MMM(locale).format(date.start),
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: DokaaCalendarColors.cream,
                        ),
                      ),
                      Text(
                        '${date.start.day}',
                        style: theme.textTheme.titleLarge?.copyWith(
                          color: Colors.white,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      festival.name.resolve(language),
                      strutStyle: context.tibetanStrutStyle(16),
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      [
                        dokaaTraditionLabel(l10n, festival.tradition),
                        if (festival.location case final place?)
                          place.resolve(language),
                      ].join(' · '),
                      strutStyle: context.tibetanStrutStyle(13),
                      style: theme.textTheme.bodySmall?.copyWith(
                        fontSize: 13,
                        color: muted,
                      ),
                    ),
                    if (days >= 0) ...[
                      const SizedBox(height: 2),
                      Text(
                        l10n.dokaa_in_days(days),
                        strutStyle: context.tibetanStrutStyle(13),
                        style: theme.textTheme.bodySmall?.copyWith(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: colors.accent,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              Icon(AppAssets.caretRight, size: 20, color: muted),
            ],
          ),
        ),
      ),
    );
  }
}

/// A festival's dates, tradition, place and description.
class _FestivalSheet extends StatelessWidget {
  const _FestivalSheet({required this.date});

  final DokaaFestivalDate date;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = context.l10n;
    final colors = DokaaCalendarColors.of(context);
    final format = DateFormat.yMMMMd(dateFormatLocale(context));
    final language = Localizations.localeOf(context).languageCode;
    final festival = date.festival;

    Widget row(IconData icon, String text) => Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 20, color: colors.accent),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              strutStyle: context.tibetanStrutStyle(14),
              style: theme.textTheme.bodyMedium,
            ),
          ),
        ],
      ),
    );

    return GroupEventSheet(
      title: festival.name.resolve(language),
      maxHeightFactor: 0.7,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 16, 24, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            row(
              AppAssets.calendarDots,
              [
                festival.durationDays == 1
                    ? format.format(date.start)
                    : '${format.format(date.start)} – '
                        '${format.format(date.end)}',
                lunarDateLine(
                  context,
                  l10n,
                  day: festival.lunarDay,
                  month: festival.lunarMonth,
                ),
              ].join('\n'),
            ),
            if (festival.location case final place?)
              row(AppAssets.mapPin, place.resolve(language)),
            const SizedBox(height: 6),
            Text(
              festival.description.resolve(language),
              strutStyle: context.tibetanStrutStyle(16),
              style: theme.textTheme.bodyLarge?.copyWith(
                fontSize: 16,
                height: 1.5,
              ),
            ),
            const SizedBox(height: 14),
            Text(
              dokaaTraditionLabel(l10n, festival.tradition),
              strutStyle: context.tibetanStrutStyle(13),
              style: theme.textTheme.bodySmall?.copyWith(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: colors.accent,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Says the festival list hasn't been approved yet.
class DokaaSampleNotice extends StatelessWidget {
  const DokaaSampleNotice({super.key});

  @override
  Widget build(BuildContext context) {
    final colors = DokaaCalendarColors.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: colors.noticeFill,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Icon(AppAssets.calendarDots, size: 18, color: colors.auspiciousText),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              context.l10n.dokaa_sample_notice,
              strutStyle: context.tibetanStrutStyle(13),
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                fontSize: 13,
                color: colors.auspiciousText,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
