// The theme takes the brand's Latin fonts. Checked for WeBuddhist in a plain
// run, and for any font with a brand file whose BRAND_FONT_UI differs.
import 'package:flutter/material.dart';
import 'package:flutter_pecha/core/brand/brand.dart';
import 'package:flutter_pecha/core/theme/app_theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

void main() {
  testWidgets('the interface font is the brand font', (tester) async {
    final theme = AppTheme.lightTheme(const Locale('en'));
    expect(
      theme.textTheme.bodyMedium!.fontFamily,
      GoogleFonts.getFont(Brand.fontUi).fontFamily,
    );
  });
}
