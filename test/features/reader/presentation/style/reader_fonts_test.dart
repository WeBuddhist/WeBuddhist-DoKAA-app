import 'package:flutter/painting.dart';
import 'package:flutter_pecha/features/reader/presentation/providers/reader_fonts_provider.dart';
import 'package:flutter_pecha/features/reader/presentation/style/reader_typography.dart';
import 'package:flutter_pecha/shared/utils/helper_functions.dart';
import 'package:flutter_test/flutter_test.dart';

const _original = ReaderFontLine.original;
const _translation = ReaderFontLine.translation;

ReaderTypography _with(ReaderFontChoices fonts) =>
    ReaderTypography(fonts: fonts);

/// A test that asks google_fonts for a family. On fake time its download,
/// stubbed out in tests, never comes back to fail a later test.
void _familyTest(String description, void Function() body) =>
    testWidgets(description, (_) async => body());

void main() {
  group('the fonts offered', () {
    test('each script lists its fonts, today\'s first', () {
      List<String> ids(ReaderScript script) => [
        for (final font in ReaderFonts.forScript(script)) font.id,
      ];
      expect(ids(ReaderScript.latin), ['source-serif-4', 'literata', 'inter']);
      expect(ids(ReaderScript.cyrillic), ids(ReaderScript.latin));
      expect(ids(ReaderScript.tibetan), [
        'babelstone',
        'noto-serif-tibetan',
        'jomolhari',
      ]);
      expect(ids(ReaderScript.chinese), [
        'noto-serif-tc',
        'lxgw-wenkai-tc',
        'noto-sans-tc',
      ]);
      expect(ids(ReaderScript.devanagari), ['mukta', 'noto-serif-devanagari']);
    });

    test('a transliteration script offers only Noto fonts that carry it', () {
      const names = {
        ReaderScript.bengali: 'Bengali',
        ReaderScript.gurmukhi: 'Gurmukhi',
        ReaderScript.gujarati: 'Gujarati',
        ReaderScript.telugu: 'Telugu',
        ReaderScript.kannada: 'Kannada',
        ReaderScript.malayalam: 'Malayalam',
        ReaderScript.sinhala: 'Sinhala',
        ReaderScript.thai: 'Thai',
        ReaderScript.myanmar: 'Myanmar',
        ReaderScript.khmer: 'Khmer',
      };
      for (final MapEntry(key: script, value: name) in names.entries) {
        expect(
          ReaderFonts.forScript(script).map((f) => f.name),
          ['Noto Serif $name', 'Noto Sans $name'],
          reason: '$script',
        );
      }
    });

    test('every role has a size for every script', () {
      const type = ReaderTypography();
      for (final role in ReaderTextRole.values) {
        for (final script in ReaderScript.values) {
          expect(
            type.line(role, script).fontSize,
            greaterThan(0),
            reason: '$role $script',
          );
        }
      }
    });

    test('Tibetan fonts are bundled, the others downloaded', () {
      for (final font in ReaderFonts.forScript(ReaderScript.tibetan)) {
        expect(font.isDownloaded, isFalse, reason: font.id);
      }
      for (final script in [
        ReaderScript.latin,
        ReaderScript.chinese,
        ReaderScript.devanagari,
      ]) {
        for (final font in ReaderFonts.forScript(script)) {
          expect(font.isDownloaded, isTrue, reason: font.id);
        }
      }
    });

    _familyTest('each downloaded font loads the family it is named after', () {
      final fonts = {
        for (final script in ReaderScript.values)
          for (final font in ReaderFonts.forScript(script)) ...{
            font,
            ReaderFonts.simplifiedFor(font),
          },
      };
      for (final font in fonts.where((font) => font.isDownloaded)) {
        final family = font.name.replaceAll(' ', '');
        expect(font.family(), '${family}_regular', reason: font.id);
      }
    });

    _familyTest('with nothing picked, lines keep today\'s fonts', () {
      const type = ReaderTypography();
      for (final language in ['en', 'bo', 'zh', 'mn']) {
        expect(
          type.family(language),
          getFontFamily(language),
          reason: language,
        );
        expect(
          type.family(language, role: ReaderTextRole.translationUnder),
          getFontFamily(language),
          reason: '$language translation',
        );
      }
      expect(type.family('bo'), 'WBTibetanContent');
    });

    _familyTest('Devanagari lines are in Mukta, Noto Serif Devanagari on '
        'pick', () {
      expect(
        const ReaderTypography().family('hi'),
        ReaderFonts.mukta.family(),
      );
      final picked = _with(
        const ReaderFontChoices().pick(
          _translation,
          ReaderScript.devanagari,
          ReaderFonts.notoSerifDevanagari,
        ),
      );
      expect(
        picked.family('hi', role: ReaderTextRole.translationUnder),
        ReaderFonts.notoSerifDevanagari.family(),
      );
    });

    _familyTest('a line\'s weight picks that weight\'s file, not a '
        'thickened regular', () {
      const type = ReaderTypography();
      final medium = type.family('en', weight: ReaderFonts.originalWeight);
      expect(medium, ReaderFonts.sourceSerif4.family(weight: FontWeight.w500));
      expect(medium, isNot(type.family('en')));
    });

    _familyTest('the line\'s script picks the list, not only its language', () {
      // Sanskrit typed in IAST stays in a Latin font.
      expect(
        const ReaderTypography().family('sa', script: ReaderScript.latin),
        ReaderFonts.sourceSerif4.family(),
      );
    });
  });

  group('picks', () {
    final jomolhari = const ReaderFontChoices().pick(
      _original,
      ReaderScript.tibetan,
      ReaderFonts.jomolhari,
    );

    _familyTest('the original and the translation keep their own pick', () {
      final both = jomolhari.pick(
        _translation,
        ReaderScript.latin,
        ReaderFonts.literata,
      );
      expect(
        both.fontFor(_original, ReaderScript.tibetan),
        ReaderFonts.jomolhari,
      );
      expect(
        both.fontFor(_translation, ReaderScript.tibetan),
        ReaderFonts.babelStone,
      );
      expect(
        both.fontFor(_translation, ReaderScript.latin),
        ReaderFonts.literata,
      );
      expect(
        both.fontFor(_original, ReaderScript.latin),
        ReaderFonts.sourceSerif4,
      );

      final type = _with(both);
      expect(type.family('bo'), 'WBTibetanUchen');
      expect(
        type.family('en', role: ReaderTextRole.translationUnder),
        ReaderFonts.literata.family(),
      );
      expect(type.family('en'), ReaderFonts.sourceSerif4.family());
    });

    test('picking the default clears the pick', () {
      final cleared = jomolhari.pick(
        _original,
        ReaderScript.tibetan,
        ReaderFonts.babelStone,
      );
      expect(cleared, const ReaderFontChoices());
      expect(cleared.toJson(), '{}');
    });

    test('a font changes no size or line height', () {
      final plain = const ReaderTypography();
      final picked = _with(jomolhari);
      for (final role in ReaderTextRole.values) {
        for (final script in ReaderScript.values) {
          final a = plain.line(role, script);
          final b = picked.line(role, script);
          expect(
            (b.fontSize, b.lineHeight),
            (a.fontSize, a.lineHeight),
            reason: '$role $script',
          );
        }
      }
    });
  });

  group('saved picks', () {
    test('round-trip, defaults left out', () {
      final choices = const ReaderFontChoices()
          .pick(_original, ReaderScript.tibetan, ReaderFonts.jomolhari)
          .pick(_translation, ReaderScript.latin, ReaderFonts.inter)
          .pick(_translation, ReaderScript.chinese, ReaderFonts.notoSerifTc);
      final json = choices.toJson();
      expect(
        json,
        '{"original":{"tibetan":"jomolhari"},"translation":{"latin":"inter"}}',
      );
      expect(ReaderFontChoices.fromJson(json), choices);
    });

    test('anything unknown reads as the default', () {
      for (final json in [
        null,
        '',
        'not json',
        '[]',
        '{"original":"jomolhari"}',
        '{"original":{"tibetan":7}}',
        // A font dropped from the list, and one from another script.
        '{"original":{"tibetan":"monlam","latin":"jomolhari"}}',
      ]) {
        expect(
          ReaderFontChoices.fromJson(json),
          const ReaderFontChoices(),
          reason: json,
        );
      }
    });
  });

  group('headings', () {
    _familyTest('Latin and Cyrillic headings are in Literata SemiBold', () {
      final literata = ReaderFonts.literata.family(weight: FontWeight.w600);
      const type = ReaderTypography();
      expect(type.headingFamily('en', ReaderScript.latin), literata);
      expect(type.headingFamily('mn', ReaderScript.cyrillic), literata);
      expect(literata, isNot(ReaderFonts.literata.family()));
      expect(type.heading(0, ReaderScript.latin).fontWeight, FontWeight.w600);
    });

    _familyTest('other headings follow the original\'s pick', () {
      final type = _with(
        const ReaderFontChoices().pick(
          _original,
          ReaderScript.tibetan,
          ReaderFonts.notoSerifTibetan,
        ),
      );
      expect(
        type.headingFamily('bo', ReaderScript.tibetan),
        'NotoSerifTibetanWB',
      );
      expect(
        const ReaderTypography().headingFamily('zh', ReaderScript.chinese),
        getFontFamily('zh'),
      );
    });
  });

  group('Simplified Chinese', () {
    const simplified = '魔军箭雨与美女诱惑';
    const traditional = '魔軍箭雨與美女誘惑';

    _familyTest('a Simplified line takes the SC font, Traditional stays', () {
      const type = ReaderTypography();
      expect(
        type.family('zh', text: simplified),
        ReaderFonts.notoSerifSc.family(),
      );
      expect(
        type.family('zh', text: traditional),
        ReaderFonts.notoSerifTc.family(),
      );
      expect(type.family('zh-hans'), ReaderFonts.notoSerifSc.family());
      expect(
        type.headingFamily('zh', ReaderScript.chinese, text: simplified),
        ReaderFonts.notoSerifSc.family(),
      );
    });

    _familyTest('the pick decides which SC font; WenKai covers both', () {
      ReaderTypography picked(ReaderFont font) => _with(
        const ReaderFontChoices().pick(_original, ReaderScript.chinese, font),
      );
      expect(
        picked(ReaderFonts.notoSansTc).family('zh', text: simplified),
        ReaderFonts.notoSansSc.family(),
      );
      expect(
        picked(ReaderFonts.lxgwWenKaiTc).family('zh', text: simplified),
        ReaderFonts.lxgwWenKaiTc.family(),
      );
    });

    _familyTest('other scripts ignore the text', () {
      expect(
        const ReaderTypography().family('bo', text: simplified),
        'WBTibetanContent',
      );
    });

    // 色不异空 has only characters both scripts share: alone, it reads as
    // Traditional.
    const shared = '色不异空';

    test('a text is Simplified when any of its lines is', () {
      expect(readerTextIsSimplified('zh', [shared, '观自在菩萨']), isTrue);
      expect(readerTextIsSimplified('zh', [shared, null]), isFalse);
      expect(readerTextIsSimplified('zh', ['色不異空', '觀自在菩薩']), isFalse);
      expect(readerTextIsSimplified('zh-Hans', const []), isTrue);
      expect(readerTextIsSimplified('lzh', ['观自在菩萨']), isTrue);
      expect(readerTextIsSimplified('bo', ['观自在菩萨']), isFalse);
      expect(readerTextIsSimplified(null, ['观自在菩萨']), isFalse);
    });

    _familyTest('every line of a Simplified text takes the SC font', () {
      const simplifiedText = ReaderTypography(
        chinese: ReaderChineseScripts(original: true),
      );
      expect(
        simplifiedText.family('zh', text: shared),
        ReaderFonts.notoSerifSc.family(),
      );
      expect(
        simplifiedText.headingFamily('zh', ReaderScript.chinese, text: shared),
        ReaderFonts.notoSerifSc.family(),
      );
      // Its verse numbers, drawn with no text, follow it too.
      expect(
        simplifiedText.family('zh', script: ReaderScript.chinese),
        ReaderFonts.notoSerifSc.family(),
      );
      // A Traditional text, and a line with no text known, stay in TC.
      expect(
        const ReaderTypography().family('zh', text: shared),
        ReaderFonts.notoSerifTc.family(),
      );
    });

    _familyTest('the original and the translation each follow their own '
        'text', () {
      const simplifiedTranslation = ReaderTypography(
        chinese: ReaderChineseScripts(translation: true),
      );
      expect(
        simplifiedTranslation.family(
          'zh',
          role: ReaderTextRole.translationUnder,
          text: shared,
        ),
        ReaderFonts.notoSerifSc.family(),
      );
      expect(
        simplifiedTranslation.family(
          'zh',
          role: ReaderTextRole.originalWithTranslation,
          text: shared,
        ),
        ReaderFonts.notoSerifTc.family(),
      );

      // Under a Tibetan original, the translation's own headings are drawn
      // in an original's role: they still follow the translation.
      const underTibetan = ReaderTypography(
        chinese: ReaderChineseScripts(
          translation: true,
          originalIsChinese: false,
        ),
      );
      expect(
        underTibetan.headingFamily('zh', ReaderScript.chinese, text: shared),
        ReaderFonts.notoSerifSc.family(),
      );
      expect(underTibetan.family('bo'), 'WBTibetanContent');
    });
  });

  group('fonts to load before the page shows', () {
    test('only downloaded fonts someone picked', () {
      const none = ReaderFontChoices();
      expect(
        none.pickedDownloads(
          original: ReaderScript.chinese,
          translation: ReaderScript.latin,
        ),
        isEmpty,
      );

      final picked = none
          .pick(_original, ReaderScript.tibetan, ReaderFonts.jomolhari)
          .pick(_translation, ReaderScript.latin, ReaderFonts.literata)
          .pick(_original, ReaderScript.chinese, ReaderFonts.lxgwWenKaiTc);
      // Jomolhari is bundled; the Chinese pick is not on this page.
      expect(
        picked.pickedDownloads(
          original: ReaderScript.tibetan,
          translation: ReaderScript.latin,
        ),
        [ReaderFonts.literata],
      );
      expect(
        picked.pickedDownloads(translation: ReaderScript.tibetan),
        isEmpty,
      );
    });

    test('a Simplified line loads its pick\'s SC font too', () {
      List<ReaderFont> downloads(ReaderFont font, {bool simplified = true}) =>
          const ReaderFontChoices()
              .pick(_translation, ReaderScript.chinese, font)
              .pickedDownloads(
                original: ReaderScript.tibetan,
                translation: ReaderScript.chinese,
                translationSimplified: simplified,
              );
      expect(downloads(ReaderFonts.notoSansTc), [
        ReaderFonts.notoSansTc,
        ReaderFonts.notoSansSc,
      ]);
      expect(downloads(ReaderFonts.notoSansTc, simplified: false), [
        ReaderFonts.notoSansTc,
      ]);
      expect(downloads(ReaderFonts.lxgwWenKaiTc), [ReaderFonts.lxgwWenKaiTc]);
      // The default is not waited for, in either script.
      expect(downloads(ReaderFonts.notoSerifTc), isEmpty);
    });

    test('the load key names each font once, sorted', () {
      expect(
        readerFontPreloadKey([
          ReaderFonts.literata,
          ReaderFonts.inter,
          ReaderFonts.literata,
        ]),
        'inter,literata',
      );
    });
  });
}
