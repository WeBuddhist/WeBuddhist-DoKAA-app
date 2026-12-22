import 'package:flutter/widgets.dart';
import 'package:flutter_pecha/core/extensions/context_ext.dart';
import 'package:flutter_pecha/core/l10n/intl_format_locale.dart';
import 'package:flutter_pecha/core/utils/tibetan_numerals.dart';
import 'package:intl/intl.dart';

/// "78,948".
String formatPracticeCount(BuildContext context, int count) =>
    NumberFormat.decimalPattern(intlFormatLocaleOf(context)).format(count);

/// "45 min", "70 hr", "70 hr 15 min". Tibetan puts the unit first.
String formatPracticeTime(BuildContext context, int milliseconds) {
  final l10n = context.l10n;
  final totalMinutes = (milliseconds / Duration.millisecondsPerMinute).round();
  final hours = totalMinutes ~/ 60;
  final minutes = totalMinutes % 60;

  String part(int value, String unit) =>
      context.isTibetanLocale
          ? '$unit ${toTibetanDigits(value)}'
          : '${formatPracticeCount(context, value)} $unit';

  return [
    if (hours > 0) part(hours, l10n.timer_duration_hr),
    if (minutes > 0 || hours == 0) part(minutes, l10n.timer_min),
  ].join(' ');
}
