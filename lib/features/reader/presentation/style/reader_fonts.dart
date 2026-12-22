import 'dart:convert';

import 'package:equatable/equatable.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_pecha/core/constants/app_config.dart';
import 'package:flutter_pecha/features/reader/presentation/style/reader_script.dart';
import 'package:google_fonts/google_fonts.dart';

/// Where a reader font's files come from.
enum ReaderFontSource {
  /// Shipped in `assets/fonts/`, always at hand.
  bundled,

  /// Fetched by google_fonts the first time it is used, then cached.
  google,
}

/// A font's function on `GoogleFonts`, such as `GoogleFonts.inter`.
typedef GoogleFontStyle =
    TextStyle Function({FontWeight? fontWeight, FontStyle? fontStyle});

/// A font a reader line can be set in.
class ReaderFont {
  const ReaderFont.bundled(this.id, this.name, {required this.label})
    : source = ReaderFontSource.bundled,
      _google = null;

  const ReaderFont.google(
    this.id,
    this.name,
    GoogleFontStyle google, {
    required this.label,
  }) : source = ReaderFontSource.google,
       _google = google;

  /// Saved with the reader's settings; never changes once shipped.
  final String id;

  /// The pubspec family, or the Google Fonts family name.
  final String name;

  /// What the font is called in the reader's font pills.
  final String label;

  final ReaderFontSource source;

  /// The font's own `GoogleFonts` function. Not `GoogleFonts.getFont`: looking
  /// a font up by name puts every Google font in the build.
  final GoogleFontStyle? _google;

  bool get isDownloaded => source == ReaderFontSource.google;

  /// The family to set on a `TextStyle`. A Google font registers each of
  /// its files as a family of its own, so [weight] and [style] pick which
  /// file is asked for; a bundled font has all its weights in one family.
  String family({
    FontWeight weight = FontWeight.w400,
    FontStyle style = FontStyle.normal,
  }) => _google?.call(fontWeight: weight, fontStyle: style).fontFamily ?? name;
}

/// Which of a verse's lines a font is picked for.
enum ReaderFontLine { original, translation }

/// The fonts the reader offers for each script.
///
/// The lists are placeholders until the fonts are tried on real texts; the
/// first of each list is its default, today's font for that script.
class ReaderFonts {
  ReaderFonts._();

  static const sourceSerif4 = ReaderFont.google(
    'source-serif-4',
    'Source Serif 4',
    GoogleFonts.sourceSerif4,
    label: 'Source Serif 4',
  );
  static const literata = ReaderFont.google(
    'literata',
    'Literata',
    GoogleFonts.literata,
    label: 'Literata',
  );
  static const inter = ReaderFont.google(
    'inter',
    'Inter',
    GoogleFonts.inter,
    label: 'Inter',
  );

  // BabelStone and Jomolhari ship as modified builds, and their licence
  // keeps those names for the unmodified fonts, so neither label uses them.
  static const babelStone = ReaderFont.bundled(
    'babelstone',
    AppConfig.tibetanContentFont,
    label: 'WB Tibetan Content',
  );
  static const notoSerifTibetan = ReaderFont.bundled(
    'noto-serif-tibetan',
    AppConfig.tibetanSystemFont,
    label: 'Noto Serif Tibetan',
  );
  static const jomolhari = ReaderFont.bundled(
    'jomolhari',
    'WBTibetanUchen',
    label: 'WB Tibetan Uchen',
  );

  static const notoSerifTc = ReaderFont.google(
    'noto-serif-tc',
    'Noto Serif TC',
    GoogleFonts.notoSerifTc,
    label: 'Noto Serif TC',
  );
  static const lxgwWenKaiTc = ReaderFont.google(
    'lxgw-wenkai-tc',
    'LXGW WenKai TC',
    GoogleFonts.lxgwWenKaiTc,
    label: 'LXGW WenKai TC',
  );
  static const notoSansTc = ReaderFont.google(
    'noto-sans-tc',
    'Noto Sans TC',
    GoogleFonts.notoSansTc,
    label: 'Noto Sans TC',
  );

  // What a Simplified line is set in when its pick is a TC font, which lacks
  // its characters. Not offered as pills: the text chooses. LXGW WenKai TC
  // carries the Simplified characters itself.
  static const notoSerifSc = ReaderFont.google(
    'noto-serif-sc',
    'Noto Serif SC',
    GoogleFonts.notoSerifSc,
    label: 'Noto Serif SC',
  );
  static const notoSansSc = ReaderFont.google(
    'noto-sans-sc',
    'Noto Sans SC',
    GoogleFonts.notoSansSc,
    label: 'Noto Sans SC',
  );

  /// The font a Simplified Chinese line takes for [font].
  static ReaderFont simplifiedFor(ReaderFont font) => switch (font.id) {
    'noto-serif-tc' => notoSerifSc,
    'noto-sans-tc' => notoSansSc,
    _ => font,
  };

  /// The brand's Hindi reading font: sturdier strokes than Noto Serif
  /// Devanagari, so a Hindi translation reads as strongly as English.
  static const mukta = ReaderFont.google(
    'mukta',
    'Mukta',
    GoogleFonts.mukta,
    label: 'Mukta',
  );
  static const notoSerifDevanagari = ReaderFont.google(
    'noto-serif-devanagari',
    'Noto Serif Devanagari',
    GoogleFonts.notoSerifDevanagari,
    label: 'Noto Serif Devanagari',
  );

  // The scripts a Tibetan or Pali original can be transliterated into:
  // Noto Serif and Noto Sans, the only fonts here that carry their letters.
  static const notoSerifBengali = ReaderFont.google(
    'noto-serif-bengali',
    'Noto Serif Bengali',
    GoogleFonts.notoSerifBengali,
    label: 'Noto Serif Bengali',
  );
  static const notoSansBengali = ReaderFont.google(
    'noto-sans-bengali',
    'Noto Sans Bengali',
    GoogleFonts.notoSansBengali,
    label: 'Noto Sans Bengali',
  );
  static const notoSerifGurmukhi = ReaderFont.google(
    'noto-serif-gurmukhi',
    'Noto Serif Gurmukhi',
    GoogleFonts.notoSerifGurmukhi,
    label: 'Noto Serif Gurmukhi',
  );
  static const notoSansGurmukhi = ReaderFont.google(
    'noto-sans-gurmukhi',
    'Noto Sans Gurmukhi',
    GoogleFonts.notoSansGurmukhi,
    label: 'Noto Sans Gurmukhi',
  );
  static const notoSerifGujarati = ReaderFont.google(
    'noto-serif-gujarati',
    'Noto Serif Gujarati',
    GoogleFonts.notoSerifGujarati,
    label: 'Noto Serif Gujarati',
  );
  static const notoSansGujarati = ReaderFont.google(
    'noto-sans-gujarati',
    'Noto Sans Gujarati',
    GoogleFonts.notoSansGujarati,
    label: 'Noto Sans Gujarati',
  );
  static const notoSerifTelugu = ReaderFont.google(
    'noto-serif-telugu',
    'Noto Serif Telugu',
    GoogleFonts.notoSerifTelugu,
    label: 'Noto Serif Telugu',
  );
  static const notoSansTelugu = ReaderFont.google(
    'noto-sans-telugu',
    'Noto Sans Telugu',
    GoogleFonts.notoSansTelugu,
    label: 'Noto Sans Telugu',
  );
  static const notoSerifKannada = ReaderFont.google(
    'noto-serif-kannada',
    'Noto Serif Kannada',
    GoogleFonts.notoSerifKannada,
    label: 'Noto Serif Kannada',
  );
  static const notoSansKannada = ReaderFont.google(
    'noto-sans-kannada',
    'Noto Sans Kannada',
    GoogleFonts.notoSansKannada,
    label: 'Noto Sans Kannada',
  );
  static const notoSerifMalayalam = ReaderFont.google(
    'noto-serif-malayalam',
    'Noto Serif Malayalam',
    GoogleFonts.notoSerifMalayalam,
    label: 'Noto Serif Malayalam',
  );
  static const notoSansMalayalam = ReaderFont.google(
    'noto-sans-malayalam',
    'Noto Sans Malayalam',
    GoogleFonts.notoSansMalayalam,
    label: 'Noto Sans Malayalam',
  );
  static const notoSerifSinhala = ReaderFont.google(
    'noto-serif-sinhala',
    'Noto Serif Sinhala',
    GoogleFonts.notoSerifSinhala,
    label: 'Noto Serif Sinhala',
  );
  static const notoSansSinhala = ReaderFont.google(
    'noto-sans-sinhala',
    'Noto Sans Sinhala',
    GoogleFonts.notoSansSinhala,
    label: 'Noto Sans Sinhala',
  );
  static const notoSerifThai = ReaderFont.google(
    'noto-serif-thai',
    'Noto Serif Thai',
    GoogleFonts.notoSerifThai,
    label: 'Noto Serif Thai',
  );
  static const notoSansThai = ReaderFont.google(
    'noto-sans-thai',
    'Noto Sans Thai',
    GoogleFonts.notoSansThai,
    label: 'Noto Sans Thai',
  );
  static const notoSerifMyanmar = ReaderFont.google(
    'noto-serif-myanmar',
    'Noto Serif Myanmar',
    GoogleFonts.notoSerifMyanmar,
    label: 'Noto Serif Myanmar',
  );
  static const notoSansMyanmar = ReaderFont.google(
    'noto-sans-myanmar',
    'Noto Sans Myanmar',
    GoogleFonts.notoSansMyanmar,
    label: 'Noto Sans Myanmar',
  );
  static const notoSerifKhmer = ReaderFont.google(
    'noto-serif-khmer',
    'Noto Serif Khmer',
    GoogleFonts.notoSerifKhmer,
    label: 'Noto Serif Khmer',
  );
  static const notoSansKhmer = ReaderFont.google(
    'noto-sans-khmer',
    'Noto Sans Khmer',
    GoogleFonts.notoSansKhmer,
    label: 'Noto Sans Khmer',
  );

  /// Latin section headings, whatever font their lines are in.
  static const latinHeading = literata;
  static const FontWeight headingWeight = FontWeight.w600;

  /// A Latin or Cyrillic original's weight: Medium, one step over its
  /// Regular translation.
  static const FontWeight originalWeight = FontWeight.w500;

  /// The fonts for [script], its default first. The original and the
  /// translation share a list, and both are upright.
  static List<ReaderFont> forScript(ReaderScript script) => switch (script) {
    // All three cover Cyrillic as well.
    ReaderScript.latin ||
    ReaderScript.cyrillic => const [sourceSerif4, literata, inter],
    ReaderScript.tibetan => const [babelStone, notoSerifTibetan, jomolhari],
    ReaderScript.chinese => const [notoSerifTc, lxgwWenKaiTc, notoSansTc],
    ReaderScript.devanagari => const [mukta, notoSerifDevanagari],
    ReaderScript.bengali => const [notoSerifBengali, notoSansBengali],
    ReaderScript.gurmukhi => const [notoSerifGurmukhi, notoSansGurmukhi],
    ReaderScript.gujarati => const [notoSerifGujarati, notoSansGujarati],
    ReaderScript.telugu => const [notoSerifTelugu, notoSansTelugu],
    ReaderScript.kannada => const [notoSerifKannada, notoSansKannada],
    ReaderScript.malayalam => const [notoSerifMalayalam, notoSansMalayalam],
    ReaderScript.sinhala => const [notoSerifSinhala, notoSansSinhala],
    ReaderScript.thai => const [notoSerifThai, notoSansThai],
    ReaderScript.myanmar => const [notoSerifMyanmar, notoSansMyanmar],
    ReaderScript.khmer => const [notoSerifKhmer, notoSansKhmer],
  };

  static ReaderFont defaultFor(ReaderScript script) => forScript(script).first;

  /// The font with [id] among [script]'s, if it is one of them.
  static ReaderFont? byId(ReaderScript script, String? id) {
    for (final font in forScript(script)) {
      if (font.id == id) return font;
    }
    return null;
  }
}

/// The fonts picked for each line and script. Only picks other than the
/// script's default are kept.
class ReaderFontChoices extends Equatable {
  const ReaderFontChoices([this.picks = const {}]);

  /// Font ids by line, then by script name.
  final Map<ReaderFontLine, Map<ReaderScript, String>> picks;

  /// The font for [line] in [script]: its pick, or the default when nothing
  /// was picked or the picked font is no longer offered.
  ReaderFont fontFor(ReaderFontLine line, ReaderScript script) =>
      ReaderFonts.byId(script, picks[line]?[script]) ??
      ReaderFonts.defaultFor(script);

  /// These choices with [font] picked for [line] in [script].
  ReaderFontChoices pick(
    ReaderFontLine line,
    ReaderScript script,
    ReaderFont font,
  ) {
    final next = {
      for (final entry in picks.entries)
        entry.key: Map<ReaderScript, String>.of(entry.value),
    };
    final forLine = next.putIfAbsent(line, () => {});
    if (font.id == ReaderFonts.defaultFor(script).id) {
      forLine.remove(script);
    } else {
      forLine[script] = font.id;
    }
    next.removeWhere((_, scripts) => scripts.isEmpty);
    return ReaderFontChoices(next);
  }

  /// The downloaded fonts picked for a page whose originals are in
  /// [original] and translations in [translation]: what to load before the
  /// page shows. Defaults are left to load as they always have. A line with
  /// Simplified Chinese text also takes its pick's SC font; the pick itself
  /// stays, for its verse numbers and lines without Simplified characters.
  List<ReaderFont> pickedDownloads({
    ReaderScript? original,
    ReaderScript? translation,
    bool originalSimplified = false,
    bool translationSimplified = false,
  }) =>
      {
        if (original != null)
          ..._pickedDownload(
            ReaderFontLine.original,
            original,
            simplified: originalSimplified,
          ),
        if (translation != null)
          ..._pickedDownload(
            ReaderFontLine.translation,
            translation,
            simplified: translationSimplified,
          ),
      }.toList();

  List<ReaderFont> _pickedDownload(
    ReaderFontLine line,
    ReaderScript script, {
    required bool simplified,
  }) {
    final font = fontFor(line, script);
    final isDefault = font.id == ReaderFonts.defaultFor(script).id;
    if (!font.isDownloaded || isDefault) return const [];
    return [
      font,
      if (simplified && script == ReaderScript.chinese)
        ReaderFonts.simplifiedFor(font),
    ];
  }

  String toJson() => jsonEncode({
    for (final line in picks.entries)
      line.key.name: {
        for (final script in line.value.entries) script.key.name: script.value,
      },
  });

  /// Reads [toJson]'s output; anything it does not recognise is dropped.
  factory ReaderFontChoices.fromJson(String? json) {
    if (json == null || json.isEmpty) return const ReaderFontChoices();
    Object? decoded;
    try {
      decoded = jsonDecode(json);
    } on FormatException {
      return const ReaderFontChoices();
    }
    if (decoded is! Map) return const ReaderFontChoices();
    var choices = const ReaderFontChoices();
    for (final line in ReaderFontLine.values) {
      final scripts = decoded[line.name];
      if (scripts is! Map) continue;
      for (final script in ReaderScript.values) {
        final id = scripts[script.name];
        final font = ReaderFonts.byId(script, id is String ? id : null);
        if (font != null) choices = choices.pick(line, script, font);
      }
    }
    return choices;
  }

  @override
  List<Object?> get props => [
    for (final line in ReaderFontLine.values)
      for (final script in ReaderScript.values) picks[line]?[script],
  ];
}
