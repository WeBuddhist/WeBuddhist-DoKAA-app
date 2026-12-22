import 'package:flutter/material.dart';
import 'package:flutter_pecha/core/extensions/context_ext.dart';
import 'package:flutter_pecha/core/l10n/intl_format_locale.dart';
import 'package:flutter_pecha/core/theme/app_colors.dart';
import 'package:flutter_pecha/features/more/domain/entities/practice_day.dart';
import 'package:flutter_pecha/features/more/presentation/utils/practice_format.dart';
import 'package:flutter_pecha/features/more/presentation/widgets/me_card.dart';
import 'package:intl/intl.dart';

/// Days practiced in each month of a year. A bar opens its month.
class PracticeYearCard extends StatelessWidget {
  const PracticeYearCard({
    super.key,
    required this.days,
    required this.selected,
    required this.today,
    required this.onMonthTap,
  });

  final PracticeDays days;

  /// The month shown above; its year is the card's.
  final DateTime selected;
  final DateTime today;
  final ValueChanged<DateTime> onMonthTap;

  @override
  Widget build(BuildContext context) {
    final locale = intlFormatLocaleOf(context);
    final textTheme = Theme.of(context).textTheme;
    final months = [
      for (var month = 1; month <= 12; month++) DateTime(selected.year, month),
    ];
    final counts = [for (final month in months) days.ofMonth(month).length];

    return MeCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          MeSpread(
            label: Text(
              DateFormat.y(locale).format(selected),
              style: meTextStyle(
                context,
                textTheme.titleMedium,
                size: 16,
                weight: FontWeight.w600,
              ),
            ),
            value: Text(
              context.l10n.group_event_duration_days(days.days.length),
              strutStyle: context.tibetanStrutStyle(14),
              style: meTextStyle(
                context,
                textTheme.bodyMedium,
                size: 14,
                color: meSecondaryTextColor(context),
              ),
            ),
          ),
          const SizedBox(height: 12),
          // Twelve columns share the width, so the labels can't grow far.
          MediaQuery.withClampedTextScaling(
            maxScaleFactor: 1.3,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                for (final (index, month) in months.indexed)
                  Expanded(
                    child: _MonthBar(
                      month: month,
                      count: counts[index],
                      isSelected: month.month == selected.month,
                      onTap:
                          month.isAfter(today) ? null : () => onMonthTap(month),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _MonthBar extends StatelessWidget {
  const _MonthBar({
    required this.month,
    required this.count,
    required this.isSelected,
    required this.onTap,
  });

  final DateTime month;
  final int count;
  final bool isSelected;
  final VoidCallback? onTap;

  static const _maxHeight = 88.0;
  static const _emptyHeight = 2.0;

  @override
  Widget build(BuildContext context) {
    final locale = intlFormatLocaleOf(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    // The chosen month leads: its count and letter are bold.
    final labelStyle = TextStyle(
      fontSize: 12,
      letterSpacing: 0,
      color:
          isSelected
              ? Theme.of(context).colorScheme.onSurface
              : meSecondaryTextColor(context),
      fontWeight: isSelected ? FontWeight.w600 : FontWeight.w400,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    final color =
        count == 0
            ? (isDark ? AppColors.chipBackgroundDark : AppColors.greyLight)
            : isSelected
            ? AppColors.planProgress
            : AppColors.planProgress.withValues(alpha: 0.4);

    return Semantics(
      button: onTap != null,
      selected: isSelected,
      label:
          '${DateFormat.yMMMM(locale).format(month)}, '
          '${context.l10n.group_event_duration_days(count)}',
      excludeSemantics: true,
      onTap: onTap,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (count > 0)
              Text(formatPracticeCount(context, count), style: labelStyle),
            const SizedBox(height: 4),
            Container(
              width: 18,
              // A full bar is every day of a 31-day month.
              height: count == 0 ? _emptyHeight : _maxHeight * count / 31,
              constraints: const BoxConstraints(minHeight: _emptyHeight),
              decoration: BoxDecoration(
                color: color,
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(4),
                ),
              ),
            ),
            const SizedBox(height: 4),
            // On one line, or a longer name lifts its bar above the others.
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                DateFormat('LLLLL', locale).format(month),
                style: labelStyle,
                maxLines: 1,
                softWrap: false,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
