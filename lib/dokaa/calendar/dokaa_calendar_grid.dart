import 'package:flutter/material.dart';
import 'package:flutter_pecha/core/extensions/context_ext.dart';
import 'package:flutter_pecha/dokaa/calendar/dokaa_calendar_colors.dart';
import 'package:flutter_pecha/dokaa/calendar/dokaa_calendar_providers.dart';
import 'package:flutter_pecha/features/calendar/presentation/calendar_l10n_utils.dart';
import 'package:flutter_pecha/features/calendar/presentation/providers/tibetan_calendar_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:table_calendar/table_calendar.dart';

/// The month: festivals filled maroon, auspicious days tinted gold, each day
/// with its lunar day underneath, and a legend.
class DokaaCalendarGrid extends ConsumerWidget {
  const DokaaCalendarGrid({super.key, required this.today});

  final DateTime today;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = DokaaCalendarColors.of(context);
    final focused = ref.watch(focusedCalendarMonthProvider);
    final selected = ref.watch(selectedCalendarDayProvider);
    final month = ref.watch(dokaaMonthProvider(focused));

    void showMonth(DateTime date) =>
        ref.read(focusedCalendarMonthProvider.notifier).state = DateTime(
          date.year,
          date.month,
        );

    Widget cell(DateTime day) {
      final date = dateOnly(day);
      final lunar = ref.watch(dokaaLunarDayProvider(date));
      final festival =
          month.festivals.where((f) => f.includes(date)).firstOrNull;
      final auspicious = month.auspicious[date];
      final locale = dateFormatLocale(context);
      final language = Localizations.localeOf(context).languageCode;
      return Semantics(
        button: true,
        selected: date == selected,
        excludeSemantics: true,
        label: [
          DateFormat.MMMMd(locale).format(date),
          lunarDayLabel(context.l10n, lunar.lunarDay),
          if (festival != null) festival.festival.name.resolve(language),
          if (auspicious != null) observanceLabel(context.l10n, auspicious),
        ].join(', '),
        child: _DayCell(
          day: date.day,
          lunarDay: lunar.lunarDay,
          isFestival: festival != null,
          isAuspicious: auspicious != null,
          isToday: date == today,
          isSelected: date == selected,
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.fromLTRB(8, 12, 8, 14),
      decoration: BoxDecoration(
        color: colors.card,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: colors.border),
      ),
      child: Column(
        children: [
          _MonthHeader(month: focused, onMonth: showMonth),
          const SizedBox(height: 8),
          TableCalendar<void>(
            firstDay: DateTime.utc(1900),
            lastDay: DateTime.utc(2100, 12, 31),
            focusedDay: focused,
            currentDay: today,
            headerVisible: false,
            startingDayOfWeek: StartingDayOfWeek.monday,
            availableGestures: AvailableGestures.horizontalSwipe,
            rowHeight: 58,
            daysOfWeekHeight: 28,
            locale: dateFormatLocale(context),
            selectedDayPredicate: (day) => isSameDay(day, selected),
            onDaySelected: (day, _) {
              ref.read(selectedCalendarDayProvider.notifier).state = dateOnly(
                day,
              );
              showMonth(day);
            },
            onPageChanged: showMonth,
            calendarBuilders: CalendarBuilders<void>(
              dowBuilder:
                  (context, day) => Center(
                    child: Text(
                      DateFormat.E(dateFormatLocale(context)).format(day),
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: Theme.of(
                          context,
                        ).colorScheme.onSurface.withValues(alpha: 0.65),
                      ),
                    ),
                  ),
              defaultBuilder: (_, day, _) => cell(day),
              todayBuilder: (_, day, _) => cell(day),
              selectedBuilder: (_, day, _) => cell(day),
              // Days of the months on either side stay blank.
              outsideBuilder: (_, _, _) => const SizedBox.shrink(),
            ),
          ),
          const SizedBox(height: 12),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 20,
            runSpacing: 6,
            children: [
              _Legend(
                color: DokaaCalendarColors.maroon,
                label: context.l10n.dokaa_legend_festival,
              ),
              _Legend(
                color: DokaaCalendarColors.marigold,
                label: context.l10n.dokaa_legend_auspicious,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _MonthHeader extends ConsumerWidget {
  const _MonthHeader({required this.month, required this.onMonth});

  final DateTime month;
  final ValueChanged<DateTime> onMonth;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final colors = DokaaCalendarColors.of(context);
    final material = MaterialLocalizations.of(context);
    final first = ref.watch(dokaaLunarDayProvider(month)).lunarMonth;
    final last =
        ref
            .watch(
              dokaaLunarDayProvider(DateTime(month.year, month.month + 1, 0)),
            )
            .lunarMonth;

    return Row(
      children: [
        IconButton(
          tooltip: material.previousMonthTooltip,
          icon: Icon(Icons.chevron_left, color: colors.accent),
          onPressed: () => onMonth(DateTime(month.year, month.month - 1)),
        ),
        Expanded(
          child: Column(
            children: [
              Text(
                DateFormat.yMMMM(dateFormatLocale(context)).format(month),
                textAlign: TextAlign.center,
                strutStyle: context.tibetanStrutStyle(18),
                style: theme.textTheme.titleMedium?.copyWith(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  color: colors.accent,
                ),
              ),
              Text(
                lunarMonthRangeLabel(context, context.l10n, first, last),
                textAlign: TextAlign.center,
                strutStyle: context.tibetanStrutStyle(13),
                style: theme.textTheme.bodySmall?.copyWith(
                  fontSize: 13,
                  color: theme.colorScheme.onSurface.withValues(alpha: 0.7),
                ),
              ),
            ],
          ),
        ),
        IconButton(
          tooltip: material.nextMonthTooltip,
          icon: Icon(Icons.chevron_right, color: colors.accent),
          onPressed: () => onMonth(DateTime(month.year, month.month + 1)),
        ),
      ],
    );
  }
}

class _DayCell extends StatelessWidget {
  const _DayCell({
    required this.day,
    required this.lunarDay,
    required this.isFestival,
    required this.isAuspicious,
    required this.isToday,
    required this.isSelected,
  });

  final int day;
  final int lunarDay;
  final bool isFestival;
  final bool isAuspicious;
  final bool isToday;
  final bool isSelected;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = DokaaCalendarColors.of(context);
    final (fill, text) = switch ((isFestival, isAuspicious)) {
      (true, _) => (DokaaCalendarColors.maroon, Colors.white),
      (_, true) => (colors.auspiciousFill, colors.auspiciousText),
      _ => (Colors.transparent, theme.colorScheme.onSurface),
    };

    return Container(
      margin: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        color: fill,
        borderRadius: BorderRadius.circular(12),
        border:
            isSelected
                ? Border.all(color: DokaaCalendarColors.marigold, width: 2.5)
                : isToday
                ? Border.all(color: colors.accent, width: 1.2)
                : null,
      ),
      alignment: Alignment.center,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              '$day',
              style: theme.textTheme.titleSmall?.copyWith(
                fontSize: 17,
                height: 1.2,
                color: text,
                fontWeight:
                    isToday || isFestival ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
            Text(
              '$lunarDay',
              style: theme.textTheme.labelSmall?.copyWith(
                fontSize: 11,
                height: 1.2,
                color: text.withValues(alpha: 0.8),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Legend extends StatelessWidget {
  const _Legend({required this.color, required this.label});

  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 12,
          height: 12,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(4),
          ),
        ),
        const SizedBox(width: 6),
        Flexible(
          child: Text(
            label,
            strutStyle: context.tibetanStrutStyle(12),
            style: Theme.of(
              context,
            ).textTheme.bodySmall?.copyWith(fontSize: 12),
          ),
        ),
      ],
    );
  }
}
