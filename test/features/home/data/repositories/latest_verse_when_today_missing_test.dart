import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_pecha/features/home/data/datasource/home_local_datasource.dart';
import 'package:flutter_pecha/features/home/data/datasource/verse_of_day_remote_datasource.dart';
import 'package:flutter_pecha/features/home/data/repositories/verse_of_day_repository.dart';
import 'package:flutter_pecha/features/home/domain/entities/verse_of_day.dart';
import 'package:flutter_pecha/features/home/presentation/utils/verse_of_day_labels.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:intl/date_symbol_data_local.dart';

/// Answers like the server: a day with no verse is `{verse_of_day: null}`,
/// and a verse with no text in the asked language has an empty `verse`.
class _Server implements HttpClientAdapter {
  _Server({required this.today, required this.texts});

  final String today;
  final Map<String, String> texts;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final date = options.queryParameters['date'] as String? ?? today;
    final text = texts[date];
    return ResponseBody.fromString(
      jsonEncode({
        'verse_of_day':
            text == null
                ? null
                : {
                  'id': 'id-$date',
                  'verse': text,
                  'verses': null,
                  'image_url': '',
                  'date': date,
                  'source': 'Source',
                },
      }),
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  late Directory folder;

  setUp(() async {
    await initializeDateFormatting();
    folder = await Directory.systemTemp.createTemp('latest_verse_test');
    Hive.init(folder.path);
    await Hive.openBox<String>(HomeLocalDatasource.boxName);
  });

  tearDown(() async {
    await Hive.close();
    await folder.delete(recursive: true);
  });

  Future<List<VerseOfDay>> verses(
    DateTime now,
    Map<String, String> texts,
  ) async {
    final dio = Dio(BaseOptions(baseUrl: 'https://example.com'))
      ..httpClientAdapter = _Server(
        today: now.toIso8601String().substring(0, 10),
        texts: texts,
      );
    final local = HomeLocalDatasource();
    final repository = VerseOfDayRepository(
      remote: VerseOfDayRemoteDatasource(dio: dio),
      local: local,
      now: () => now,
    );
    await repository.refreshRecentVerses(language: 'hi');
    return [
      for (final verse in local.readRecentVerses('hi')!) verse.toEntity(),
    ];
  }

  String label(VerseOfDay verse, DateTime now) => verseOfDayDateLabel(
    date: verse.date,
    now: now,
    todayLabel: 'Today',
    intlLocale: 'en',
    useTibetanDigits: false,
  );

  test(
    'shows the latest verse, with its own date, when today has none',
    () async {
      final now = DateTime(2026, 12, 31, 9);
      final shown = await verses(now, {
        '2026-12-28': 'Older',
        '2026-12-29': 'Latest',
      });

      expect(shown.map((v) => v.verse), ['Latest', 'Older']);
      expect(label(shown.first, now), isNotEmpty);
      expect(label(shown.first, now), isNot('Today'));
    },
  );

  test('skips today when it has no text in the app language', () async {
    final now = DateTime(2026, 12, 26, 9);
    final shown = await verses(now, {
      '2026-12-25': 'Hindi text',
      '2026-12-26': '',
    });

    expect(shown.map((v) => v.verse), ['Hindi text']);
  });

  test('reaches back six days, as far as the server keeps verses', () async {
    const texts = {'2026-12-29': 'Latest'};

    expect(await verses(DateTime(2027, 1, 4, 9), texts), hasLength(1));
    expect(await verses(DateTime(2027, 1, 5, 9), texts), isEmpty);
  });
}
