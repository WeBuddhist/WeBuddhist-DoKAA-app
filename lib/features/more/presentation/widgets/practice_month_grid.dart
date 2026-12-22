import 'package:flutter/material.dart';
import 'package:flutter_pecha/core/extensions/context_ext.dart';
import 'package:flutter_pecha/core/l10n/intl_format_locale.dart';
import 'package:flutter_pecha/core/theme/app_colors.dart';
import 'package:flutter_pecha/features/more/presentation/widgets/me_card.dart';
import 'package:intl/intl.dart';

/// A month, Monday first, with the streak's days as beads: days in a row are
/// joined by a thread, like beads on a mala.
///
/// With [onDayTap] each day up to [today] is a button and [selected] is
/// ringed. Without it the grid is a picture: screen readers skip it, so the
/// month's count has to be said beside it.
class PracticeMonthGrid extends StatelessWidget {
  const PracticeMonthGrid({
    super.key,
    required this.month,
    required this.practiced,
    required this.today,
    this.selected,
    this.onDayTap,
  });

  final DateTime month;
  final Set<DateTime> practiced;
  final DateTime today;
  final DateTime? selected;
  final ValueChanged<DateTime>? onDayTap;

  @override
  Widget build(BuildContext context) {
    final weekdays = _weekdays(context);
    final daysInMonth = DateUtils.getDaysInMonth(month.year, month.month);
    final blanks = DateTime(month.year, month.month).weekday - 1;
    final weeks = ((blanks + daysInMonth) / 7).ceil();

    final grid = Column(
      children: [
        ExcludeSemantics(
          child: Row(
            children: [
              for (var weekday = 1; weekday <= 7; weekday++)
                Expanded(
                  child: Text(
                    weekdays[weekday - 1],
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 12,
                      height: context.isTibetanLocale ? null : 1.2,
                      letterSpacing: 0,
                      color: meSecondaryTextColor(context),
                    ),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 4),
        for (var week = 0; week < weeks; week++)
          Row(
            children: [
              for (var column = 0; column < 7; column++)
                Expanded(
                  child: _cell(week * 7 + column - blanks + 1, daysInMonth),
                ),
            ],
          ),
      ],
    );

    // The beads are a fixed size, so the largest text would not fit them.
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.3,
      child: onDayTap == null ? ExcludeSemantics(child: grid) : grid,
    );
  }

  /// Monday first.
  List<String> _weekdays(BuildContext context) {
    if (context.isTibetanLocale) {
      // Flutter's narrow names are the full ones in Tibetan.
      final l10n = context.l10n;
      return [
        l10n.weekday_monday,
        l10n.weekday_tuesday,
        l10n.weekday_wednesday,
        l10n.weekday_thursday,
        l10n.weekday_friday,
        l10n.weekday_saturday,
        l10n.weekday_sunday,
      ];
    }
    final narrow = MaterialLocalizations.of(context).narrowWeekdays;
    return [...narrow.skip(1), narrow.first];
  }

  Widget _cell(int day, int daysInMonth) {
    if (day < 1 || day > daysInMonth) return const SizedBox.shrink();
    final date = DateTime(month.year, month.month, day);
    bool isBead(int d) =>
        d >= 1 &&
        d <= daysInMonth &&
        practiced.contains(DateTime(month.year, month.month, d));

    final done = isBead(day);
    final onTap = onDayTap;
    return _DayCell(
      date: date,
      done: done,
      joinedBefore: done && isBead(day - 1),
      joinedAfter: done && isBead(day + 1),
      isFuture: date.isAfter(today),
      ringed: onTap == null ? date == today : date == selected,
      onTap: onTap == null || date.isAfter(today) ? null : () => onTap(date),
      height: onTap == null ? 40 : 44,
    );
  }
}

class _DayCell extends StatelessWidget {
  const _DayCell({
    required this.date,
    required this.done,
    required this.joinedBefore,
    required this.joinedAfter,
    required this.isFuture,
    required this.ringed,
    required this.onTap,
    required this.height,
  });

  final DateTime date;
  final bool done;
  final bool joinedBefore;
  final bool joinedAfter;
  final bool isFuture;
  final bool ringed;
  final VoidCallback? onTap;
  final double height;

  static const _beadSize = 34.0;
  static const _beadColor = AppColors.planProgress;

  @override
  Widget build(BuildContext context) {
    final onSurface = Theme.of(context).colorScheme.onSurface;
    final textColor =
        done
            ? Colors.black
            : isFuture
            ? AppColors.grey600
            : meSecondaryTextColor(context);

    final cell = SizedBox(
      height: height,
      child: Stack(
        alignment: Alignment.center,
        children: [
          if (joinedBefore || joinedAfter)
            Positioned.fill(
              child: CustomPaint(
                painter: _ThreadPainter(
                  before: joinedBefore,
                  after: joinedAfter,
                ),
              ),
            ),
          if (ringed)
            Container(
              width: _beadSize + 8,
              height: _beadSize + 8,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: onSurface, width: 2),
                // Cuts the thread, so the ring reads on its own.
                color:
                    Theme.of(context).brightness == Brightness.dark
                        ? AppColors.cardDark
                        : AppColors.surfaceWhite,
              ),
            ),
          Container(
            width: _beadSize,
            height: _beadSize,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: done ? _beadColor : null,
            ),
            child: Text(
              '${date.day}',
              style: TextStyle(
                fontSize: 14,
                letterSpacing: 0,
                height: 1,
                color: textColor,
                fontWeight: done ? FontWeight.w500 : FontWeight.w400,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ],
      ),
    );
    if (onTap == null) return ExcludeSemantics(child: cell);

    final label = DateFormat.MMMMd(intlFormatLocaleOf(context)).format(date);
    return Semantics(
      button: true,
      selected: ringed,
      label: done ? '$label, ${context.l10n.me_day_practiced}' : label,
      excludeSemantics: true,
      onTap: onTap,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: cell,
      ),
    );
  }
}

/// The thread to the edges of the cell, where the next day's takes over. Not
/// smoothed: cells end between pixels, and two smoothed ends leave a seam.
class _ThreadPainter extends CustomPainter {
  const _ThreadPainter({required this.before, required this.after});

  final bool before;
  final bool after;

  static const _thickness = 4.0;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    canvas.drawRect(
      Rect.fromLTRB(
        before ? 0 : center.dx,
        center.dy - _thickness / 2,
        after ? size.width : center.dx,
        center.dy + _thickness / 2,
      ),
      Paint()
        ..color = _DayCell._beadColor
        ..isAntiAlias = false,
    );
  }

  @override
  bool shouldRepaint(_ThreadPainter old) =>
      old.before != before || old.after != after;
}
