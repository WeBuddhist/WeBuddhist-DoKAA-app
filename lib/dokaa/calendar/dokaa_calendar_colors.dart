import 'package:flutter/material.dart';

/// The DoKAA calendar's colours: monastery maroon with marigold and gold.
/// Placeholders until the Department sends its theme.
class DokaaCalendarColors {
  const DokaaCalendarColors._(this._dark);

  factory DokaaCalendarColors.of(BuildContext context) =>
      DokaaCalendarColors._(Theme.of(context).brightness == Brightness.dark);

  final bool _dark;

  static const maroon = Color(0xFF7A1F2B);
  static const maroonDeep = Color(0xFF4E1019);
  static const marigold = Color(0xFFF2A33A);
  static const cream = Color(0xFFFFF3DC);

  Color get page => _dark ? const Color(0xFF140D0D) : const Color(0xFFFFFAF1);
  Color get card => _dark ? const Color(0xFF241919) : Colors.white;
  Color get border => _dark ? const Color(0xFF3D2A2A) : const Color(0xFFF0E2C8);

  /// Titles and links on [page] and [card].
  Color get accent => _dark ? const Color(0xFFF6B95C) : maroon;

  Color get auspiciousFill =>
      _dark ? const Color(0xFF3B2B14) : const Color(0xFFFFEBC4);

  Color get auspiciousText =>
      _dark ? const Color(0xFFF6CD8B) : const Color(0xFF7A4A00);

  Color get noticeFill =>
      _dark ? const Color(0xFF2E2415) : const Color(0xFFFFF3DC);
}
