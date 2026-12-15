import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kIsWeb, visibleForTesting;
import 'package:flutter_pecha/core/l10n/generated/app_localizations.dart';
import 'package:flutter_pecha/core/utils/app_logger.dart';
import 'package:flutter_pecha/features/home/domain/entities/verse_of_day.dart';
import 'package:flutter_pecha/features/home/domain/utils/verse_of_day_dates.dart';
import 'package:home_widget/home_widget.dart';
import 'package:package_info_plus/package_info_plus.dart';

/// The Verse of the day home screen widget (iOS `VerseWidget` in the
/// TimerWidget extension, Android `VerseWidgetProvider`).
///
/// The app feeds it: each time the week of verses loads, today's verse and the
/// widget's labels are saved to the widget's storage and the widget is
/// reloaded. The widget never calls the API. When the saved verse is not from
/// the device's today it shows [VerseHomeWidgetKeys.ready] instead, until the
/// app runs and saves the new day's verse.
abstract final class VerseHomeWidgetKeys {
  static const text = 'verse_text';
  static const source = 'verse_source';

  /// `YYYY-MM-DD` ([verseOfDayDateKey]); the widget compares it with its own
  /// local date.
  static const date = 'verse_date';
  static const label = 'verse_label';
  static const ready = 'verse_ready';
  static const open = 'verse_open';
}

/// The WidgetKit `kind` of the iOS widget.
const verseHomeWidgetIOSName = 'VerseWidget';

/// The Android `AppWidgetProvider`, by its full class name: the class lives in
/// `org.pecha.app` while each flavor has its own applicationId.
const verseHomeWidgetAndroidName = 'org.pecha.app.VerseWidgetProvider';

/// What the widget shows: today's verse (or none) and its labels, in the app
/// language.
class VerseHomeWidgetContent {
  const VerseHomeWidgetContent({
    required this.verse,
    required this.label,
    required this.ready,
    required this.open,
    this.clearsVerse = false,
  });

  /// Today's verse, or null when the week has none for today yet.
  final VerseOfDay? verse;

  /// The week has loaded and has no verse for today, so a saved verse must
  /// go: it may be another language's or tradition's.
  final bool clearsVerse;
  final String label;
  final String ready;
  final String open;

  /// The values to save, by [VerseHomeWidgetKeys] key. Without a verse for
  /// today the verse keys are emptied when [clearsVerse], so the widget shows
  /// [ready]; otherwise (the week still loading or failed) they are left out
  /// and the last saved verse stays until its day has passed.
  Map<String, String> toWidgetData() {
    final verse = this.verse;
    return {
      VerseHomeWidgetKeys.label: label,
      VerseHomeWidgetKeys.ready: ready,
      VerseHomeWidgetKeys.open: open,
      if (verse != null) ...{
        VerseHomeWidgetKeys.text: verse.verse.trim(),
        VerseHomeWidgetKeys.source: verse.source.trim(),
        VerseHomeWidgetKeys.date: verseOfDayDateKey(
          parseVerseOfDayDate(verse.date)!,
        ),
      } else if (clearsVerse) ...{
        VerseHomeWidgetKeys.text: '',
        VerseHomeWidgetKeys.source: '',
        VerseHomeWidgetKeys.date: '',
      },
    };
  }
}

/// The widget's content for [verses] (the week, newest first) on [now]: the
/// verse dated the device's today, if any has text. [verses] is null while
/// the week is loading or after it failed to load.
VerseHomeWidgetContent verseHomeWidgetContent({
  required List<VerseOfDay>? verses,
  required DateTime now,
  required AppLocalizations l10n,
}) {
  final today = verseOfDayDateKey(now);
  VerseOfDay? todays;
  for (final verse in verses ?? const <VerseOfDay>[]) {
    final date = parseVerseOfDayDate(verse.date);
    if (date == null || verse.verse.trim().isEmpty) continue;
    if (verseOfDayDateKey(date) == today) {
      todays = verse;
      break;
    }
  }
  return VerseHomeWidgetContent(
    verse: todays,
    label: l10n.home_widget_verse_label,
    ready: l10n.home_widget_verse_ready,
    open: l10n.home_widget_open_app,
    clearsVerse: todays == null && verses != null,
  );
}

/// Where the widget's data goes: `home_widget` on iOS and Android.
abstract interface class VerseHomeWidgetPlatform {
  Future<void> save(String key, String value);
  Future<void> reload();
}

class _HomeWidgetPlatform implements VerseHomeWidgetPlatform {
  const _HomeWidgetPlatform();

  @override
  Future<void> save(String key, String value) =>
      HomeWidget.saveWidgetData<String>(key, value);

  @override
  Future<void> reload() => HomeWidget.updateWidget(
    iOSName: verseHomeWidgetIOSName,
    qualifiedAndroidName: verseHomeWidgetAndroidName,
  );
}

/// Saves [VerseHomeWidgetContent] to the widget and reloads it, skipping
/// content it has already saved this run.
class VerseHomeWidgetWriter {
  VerseHomeWidgetWriter({VerseHomeWidgetPlatform? platform})
    : _platform = platform ?? const _HomeWidgetPlatform();

  /// The one the app uses; null on platforms without home screen widgets.
  static final VerseHomeWidgetWriter? instance =
      _supported ? VerseHomeWidgetWriter() : null;

  static bool get _supported =>
      !kIsWeb && (Platform.isIOS || Platform.isAndroid);

  static final _logger = AppLogger('VerseHomeWidget');

  final VerseHomeWidgetPlatform _platform;
  Map<String, String>? _saved;

  Future<void> write(VerseHomeWidgetContent content) async {
    final data = content.toWidgetData();
    final saved = _saved;
    final changed =
        saved == null ||
        data.entries.any((entry) => saved[entry.key] != entry.value);
    if (!changed) return;
    try {
      for (final entry in data.entries) {
        await _platform.save(entry.key, entry.value);
      }
      await _platform.reload();
      _saved = {...?saved, ...data};
    } catch (e, stackTrace) {
      // A widget that misses an update is not worth an error for the user.
      _logger.warning('Could not update the verse widget', e, stackTrace);
    }
  }

  @visibleForTesting
  Map<String, String>? get saved => _saved;
}

/// Points `home_widget` at this app's App Group on iOS, `group.<bundle id>`,
/// so each flavor's widget reads its own app's data. Android needs none.
Future<void> configureVerseHomeWidget() async {
  if (kIsWeb || !Platform.isIOS) return;
  try {
    final info = await PackageInfo.fromPlatform();
    await HomeWidget.setAppGroupId('group.${info.packageName}');
  } catch (e, stackTrace) {
    AppLogger(
      'VerseHomeWidget',
    ).warning('Could not set the widget App Group', e, stackTrace);
  }
}
