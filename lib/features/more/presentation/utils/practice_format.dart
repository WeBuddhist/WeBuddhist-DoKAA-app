import 'dart:math';

import 'package:flutter/widgets.dart';
import 'package:flutter_pecha/core/extensions/context_ext.dart';
import 'package:flutter_pecha/core/l10n/intl_format_locale.dart';
import 'package:flutter_pecha/core/utils/tibetan_numerals.dart';
import 'package:intl/intl.dart';

/// "78,948", in the reader's digits.
String formatPracticeCount(BuildContext context, int count) {
  final formatted = NumberFormat.decimalPattern(
    intlFormatLocaleOf(context),
  ).format(count);
  return context.isTibetanLocale ? toTibetanDigits(formatted) : formatted;
}

/// "45 min", "70 hr", "70 hr 15 min". Tibetan puts the unit first. Any practice
/// is at least a minute, so a short one never reads as "0 min".
String formatPracticeTime(BuildContext context, int milliseconds) {
  final l10n = context.l10n;
  final rounded = (milliseconds / Duration.millisecondsPerMinute).round();
  final totalMinutes = milliseconds > 0 ? max(1, rounded) : rounded;
  final hours = totalMinutes ~/ 60;
  final minutes = totalMinutes % 60;

  String part(int value, String unit) {
    final count = formatPracticeCount(context, value);
    return context.isTibetanLocale ? '$unit $count' : '$count $unit';
  }

  return [
    if (hours > 0) part(hours, l10n.timer_duration_hr),
    if (minutes > 0 || hours == 0) part(minutes, l10n.timer_min),
  ].join(' ');
}
