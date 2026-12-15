import 'package:flutter/widgets.dart';
import 'package:flutter_pecha/core/l10n/generated/app_localizations.dart';
import 'package:flutter_pecha/features/home/domain/entities/verse_of_day.dart';
import 'package:flutter_pecha/features/home/presentation/utils/verse_home_widget.dart';
import 'package:flutter_test/flutter_test.dart';

VerseOfDay _verse(String date, {String text = 'Verse', String source = ''}) =>
    VerseOfDay(
      id: 'v-$date',
      verse: text,
      imageUrl: '',
      date: date,
      source: source,
    );

class _RecordingPlatform implements VerseHomeWidgetPlatform {
  final saves = <String, String>{};
  int reloads = 0;
  bool fail = false;

  @override
  Future<void> save(String key, String value) async {
    if (fail) throw StateError('no channel');
    saves[key] = value;
  }

  @override
  Future<void> reload() async => reloads++;
}

void main() {
  final l10n = lookupAppLocalizations(const Locale('en'));
  final now = DateTime(2026, 12, 15, 8, 30);

  group('verseHomeWidgetContent', () {
    test("picks today's verse from the week, newest first", () {
      final content = verseHomeWidgetContent(
        verses: [
          _verse('2026-12-15', text: ' Today ', source: ' Dhammapada 1 '),
          _verse('2026-12-14', text: 'Yesterday'),
        ],
        now: now,
        l10n: l10n,
      );

      expect(content.toWidgetData(), {
        VerseHomeWidgetKeys.label: 'Verse of the day',
        VerseHomeWidgetKeys.ready: "Today's verse is ready.",
        VerseHomeWidgetKeys.open: 'Open WeBuddhist',
        VerseHomeWidgetKeys.text: 'Today',
        VerseHomeWidgetKeys.source: 'Dhammapada 1',
        VerseHomeWidgetKeys.date: '2026-12-15',
      });
    });

    test('a loaded week without a verse for today clears the saved verse', () {
      final content = verseHomeWidgetContent(
        verses: [_verse('2026-12-14'), _verse('2026-12-13')],
        now: now,
        l10n: l10n,
      );

      expect(content.verse, isNull);
      expect(content.toWidgetData(), {
        VerseHomeWidgetKeys.label: 'Verse of the day',
        VerseHomeWidgetKeys.ready: "Today's verse is ready.",
        VerseHomeWidgetKeys.open: 'Open WeBuddhist',
        VerseHomeWidgetKeys.text: '',
        VerseHomeWidgetKeys.source: '',
        VerseHomeWidgetKeys.date: '',
      });
    });

    test('while the week loads only the labels are saved', () {
      final content = verseHomeWidgetContent(
        verses: null,
        now: now,
        l10n: l10n,
      );

      expect(content.toWidgetData().keys, [
        VerseHomeWidgetKeys.label,
        VerseHomeWidgetKeys.ready,
        VerseHomeWidgetKeys.open,
      ]);
    });

    test("skips a today's verse with no text", () {
      final content = verseHomeWidgetContent(
        verses: [_verse('2026-12-15', text: '  ')],
        now: now,
        l10n: l10n,
      );

      expect(content.verse, isNull);
    });

    test('labels follow the app language', () {
      final content = verseHomeWidgetContent(
        verses: null,
        now: now,
        l10n: lookupAppLocalizations(const Locale('it')),
      );

      expect(content.label, 'Strofa del giorno');
    });
  });

  group('VerseHomeWidgetWriter', () {
    test('saves every value, then reloads the widget once', () async {
      final platform = _RecordingPlatform();
      final writer = VerseHomeWidgetWriter(platform: platform);
      final content = verseHomeWidgetContent(
        verses: [_verse('2026-12-15', text: 'Today')],
        now: now,
        l10n: l10n,
      );

      await writer.write(content);

      expect(platform.saves, content.toWidgetData());
      expect(platform.reloads, 1);
    });

    test('writes nothing when the content has not changed', () async {
      final platform = _RecordingPlatform();
      final writer = VerseHomeWidgetWriter(platform: platform);
      VerseHomeWidgetContent content() => verseHomeWidgetContent(
        verses: [_verse('2026-12-15', text: 'Today')],
        now: now,
        l10n: l10n,
      );

      await writer.write(content());
      await writer.write(content());

      expect(platform.reloads, 1);
    });

    test('a loading week keeps the saved verse', () async {
      final platform = _RecordingPlatform();
      final writer = VerseHomeWidgetWriter(platform: platform);
      await writer.write(
        verseHomeWidgetContent(
          verses: [_verse('2026-12-15', text: 'Today')],
          now: now,
          l10n: l10n,
        ),
      );

      await writer.write(
        verseHomeWidgetContent(
          verses: null,
          now: now,
          l10n: lookupAppLocalizations(const Locale('it')),
        ),
      );

      expect(platform.saves[VerseHomeWidgetKeys.text], 'Today');
      expect(platform.saves[VerseHomeWidgetKeys.label], 'Strofa del giorno');
      expect(platform.reloads, 2);
    });

    test('another selection with no verse today clears the old one', () async {
      final platform = _RecordingPlatform();
      final writer = VerseHomeWidgetWriter(platform: platform);
      await writer.write(
        verseHomeWidgetContent(
          verses: [_verse('2026-12-15', text: 'Today')],
          now: now,
          l10n: l10n,
        ),
      );

      // Say the language changed and the new week has nothing for today yet.
      await writer.write(
        verseHomeWidgetContent(
          verses: [_verse('2026-12-14', text: 'Ieri')],
          now: now,
          l10n: lookupAppLocalizations(const Locale('it')),
        ),
      );

      expect(platform.saves[VerseHomeWidgetKeys.text], '');
      expect(platform.saves[VerseHomeWidgetKeys.date], '');
      expect(platform.reloads, 2);
    });

    test('a failing channel is swallowed and retried next time', () async {
      final platform = _RecordingPlatform()..fail = true;
      final writer = VerseHomeWidgetWriter(platform: platform);
      final content = verseHomeWidgetContent(
        verses: [_verse('2026-12-15', text: 'Today')],
        now: now,
        l10n: l10n,
      );

      await writer.write(content);
      expect(writer.saved, isNull);

      platform.fail = false;
      await writer.write(content);
      expect(platform.reloads, 1);
    });
  });
}
