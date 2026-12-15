import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_pecha/core/storage/storage_service.dart';
import 'package:flutter_pecha/features/library/data/datasource/library_remote_datasource.dart';
import 'package:flutter_pecha/features/library/data/offline/offline_library_datasource.dart';
import 'package:flutter_pecha/features/library/data/offline/offline_text_saver.dart';
import 'package:flutter_pecha/features/library/data/offline/offline_text_store.dart';
import 'package:flutter_pecha/features/library/data/repositories/library_repository.dart';
import 'package:flutter_pecha/features/reader/data/reading_place_store.dart';
import 'package:flutter_pecha/features/texts/data/repositories/texts_repository.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../library_test_server.dart';

/// Every request fails as it does in airplane mode.
Dio _offlineDio() {
  final dio = Dio(BaseOptions(baseUrl: 'https://library.test'));
  dio.httpClientAdapter = FakeHttpAdapter(
    (options) async =>
        throw DioException.connectionError(
          requestOptions: options,
          reason: 'offline',
        ),
  );
  return dio;
}

String _slice(String content, Uri uri) => String.fromCharCodes(
  content.runes.toList().sublist(
    int.parse(uri.queryParameters['span_start']!),
    int.parse(uri.queryParameters['span_end']!),
  ),
);

/// Edition e1 of text t1 (`abcdefghi`, verses a1..a3) and its translation
/// e2 of text t2 (`ABCDEFGHI`, verses b1..b3) aligned verse by verse.
Map<String, ResponseBody Function(Uri)> _routes({
  String original = 'abcdefghi',
  String license = 'public',
  List<String> editions = const ['e1'],
}) => {
  '/v2/editions/e1': (_) => jsonBody({'id': 'e1', 'text_id': 't1'}),
  '/v2/texts/t1':
      (_) => jsonBody({
        ...textJson('t1', editions: editions, translations: ['t2']),
        'license': license,
      }),
  '/v2/editions/e1/segmentation/segments':
      (_) => jsonBody(pageJson(threeVerses('a'))),
  '/v2/editions/e1/content': (uri) => jsonBody(_slice(original, uri)),
  '/v2/editions/e1/yigchungs': (_) => jsonBody([]),
  '/v2/editions/e1/table-of-contents':
      (_) => jsonBody([
        {
          'id': 'toc',
          'edition_id': 'e1',
          'sections': [
            {
              'id': 'h2',
              'title': {'en': 'Two'},
              'span': {'start': 3, 'end': 9},
            },
          ],
        },
      ]),
  '/v2/editions/e2': (_) => jsonBody({'id': 'e2', 'text_id': 't2'}),
  '/v2/texts/t2':
      (_) => jsonBody(
        textJson('t2', language: 'en', translationOf: 't1', editions: ['e2']),
      ),
  '/v2/editions/e2/segmentation/segments':
      (_) => jsonBody(pageJson(threeVerses('b'))),
  '/v2/editions/e2/content': (uri) => jsonBody(_slice('ABCDEFGHI', uri)),
  '/v2/editions/e2/yigchungs': (_) => jsonBody([]),
  '/v2/editions/e2/alignments/e1':
      (_) => jsonBody(
        pageJson([
          alignmentJson('b1', 'a1'),
          alignmentJson('b2', 'a2'),
          alignmentJson('b3', 'a3'),
        ]),
      ),
};

/// Waits for [done], which background work makes true, up to two seconds.
Future<void> _until(bool Function() done) async {
  for (var i = 0; i < 200 && !done(); i++) {
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
  expect(done(), isTrue);
}

class _MemoryStorage implements StorageService {
  final Map<String, Object?> values = {};

  @override
  Future<T?> get<T>(String key) async => values[key] as T?;

  @override
  Future<bool> set<T>(String key, T value) async {
    values[key] = value;
    return true;
  }

  @override
  Future<bool> delete(String key) async => values.remove(key) != null;

  @override
  Future<bool> clear() async {
    values.clear();
    return true;
  }

  @override
  Future<bool> containsKey(String key) async => values.containsKey(key);
}

void main() {
  late Directory directory;
  late DateTime now;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('offline_texts_test');
    now = DateTime(2026, 12, 15, 9);
  });

  tearDown(() async {
    if (await directory.exists()) await directory.delete(recursive: true);
  });

  OfflineTextStore store({int maxBytes = 1 << 20}) => OfflineTextStore(
    directory: () async => directory,
    maxBytes: maxBytes,
    clock: () => now,
  );

  OfflineTextSaver saver(
    LibraryTestServer server,
    OfflineTextStore store, {
    List<String>? replaced,
  }) => OfflineTextSaver(
    remote: LibraryRemoteDatasource(dio: server.dio()),
    store: store,
    clock: () => now,
    onReplaced: (id) => replaced?.add(id),
  );

  LibraryRepository offlineRepository(OfflineTextStore store) =>
      LibraryRepository(
        datasource: OfflineLibraryDatasource(dio: _offlineDio(), store: store),
      );

  group('a text opened once reads offline', () {
    test('first page, a jump, the page before it and the outline', () async {
      final kept = store();
      await saver(LibraryTestServer(_routes()), kept).keep('e1');

      // A fresh store, as after the app restarts: read from the files.
      final library = offlineRepository(store());
      final first = await library.loadWindow(
        editionId: 'e1',
        direction: 'next',
        size: 1,
      );
      expect(first.segments.single.lines, ['abc']);

      // A verse never paged to before: one jump from the table of contents.
      final jump = await library.loadWindow(
        editionId: 'e1',
        anchorSegmentId: 'a3',
        direction: 'next',
        size: 1,
      );
      expect(jump.segments.single.id, 'a3');
      expect(jump.segments.single.lines, ['ghi']);

      final before = await library.loadWindow(
        editionId: 'e1',
        anchorSegmentId: 'a3',
        direction: 'previous',
        size: 2,
      );
      expect(before.segments.map((s) => s.lines.single), ['abc', 'def']);

      final outline = await library.getOutline('e1');
      expect(outline.single.segmentId, 'a2');
      expect((await library.resolveEdition('e1')).textId, 't1');
      expect((await library.getText('t1')).id, 't1');
      // Links carry the text id; it resolves to the kept edition offline.
      expect((await library.resolveEdition('t1')).id, 'e1');
    });

    test('a link to a text opens its kept edition when another is the '
        'main one', () async {
      final server = LibraryTestServer(_routes(editions: ['e0', 'e1']));
      await saver(server, store()).keep('e1');

      final library = offlineRepository(store());
      expect((await library.resolveEdition('t1')).id, 'e1');
    });

    test(
      'a translation opens paired with the text it was read under',
      () async {
        final server = LibraryTestServer(_routes());
        final kept = store();
        await saver(server, kept).keep('e1');
        await saver(server, kept).keep('e2', pairedWith: 'e1');
        // Asked both ways round; the one the library lacks is kept empty.
        expect(server.count('/v2/editions/e1/alignments/e2'), 1);

        // A fresh store, as after the app restarts: read from the files.
        final library = offlineRepository(store());
        final paired = await library.loadWindow(
          editionId: 'e2',
          primaryEditionId: 'e1',
          anchorSegmentId: 'a2',
          direction: 'next',
          size: 1,
        );
        expect(paired.segments.single.id, 'b2');
        expect(paired.segments.single.lines, ['DEF']);
        expect(paired.segments.single.number, 2);
      },
    );

    test('content cut from the kept text matches the library span', () async {
      final kept = store();
      await saver(
        LibraryTestServer(_routes(original: 'ཀཁགངཅཆཇཉཏ')),
        kept,
      ).keep('e1');
      final text = await kept.read('e1');
      expect(text!.contentBetween(3, 6), 'ངཅཆ');
      expect(text.contentBetween(0, 10), isNull);
    });

    test('a text that is not openly licensed is not kept', () async {
      final kept = store();
      await saver(
        LibraryTestServer(_routes(license: 'unknown')),
        kept,
      ).keep('e1');
      expect(kept.entry('e1'), isNull);
    });
  });

  group('OfflineTextStore', () {
    test('the index survives a restart', () async {
      await saver(LibraryTestServer(_routes()), store()).keep('e1');
      final reopened = store();
      await reopened.init();
      expect(reopened.entry('e1')?.textId, 't1');
      expect((await reopened.read('e1'))?.content, 'abcdefghi');
    });

    test('the least recently opened goes first, never one on screen', () async {
      final server = LibraryTestServer(_routes());
      final probe = store();
      await saver(server, probe).keep('e1');
      final oneText = probe.entry('e1')!.bytes;
      await probe.remove('e1');

      // Room for about one and a half texts.
      final kept = store(maxBytes: oneText * 3 ~/ 2);
      final keeper = saver(server, kept);
      await keeper.keep('e1');
      now = now.add(const Duration(minutes: 1));
      kept.hold('e1');
      await keeper.keep('e2');
      expect(kept.entry('e1'), isNotNull, reason: 'held on screen');

      // Let go, it is removed to bring the store back under its cap.
      kept.release('e1');
      await _until(() => kept.entry('e1') == null);
      expect(kept.entry('e2'), isNotNull);
      final restarted = store();
      await restarted.init();
      expect(restarted.entry('e1'), isNull, reason: 'index saved');
    });

    test('a text not opened for two weeks is removed', () async {
      final server = LibraryTestServer(_routes());
      final kept = store();
      final keeper = saver(server, kept);
      await keeper.keep('e1');
      await keeper.keep('e2');
      now = now.add(const Duration(days: 10));
      await keeper.keep('e2');

      // Four days later e1 has gone 14 days unopened; e2 only 4.
      now = now.add(const Duration(days: 4, minutes: 1));
      final restarted = store();
      await restarted.init();
      expect(restarted.entry('e1'), isNull);
      expect(restarted.entry('e2'), isNotNull);
      expect(File('${directory.path}/e1.json.gz').existsSync(), isFalse);
    });

    test('a text read only offline is not removed as idle', () async {
      final server = LibraryTestServer(_routes());
      final kept = store();
      await saver(server, kept).keep('e1');
      final offline = OfflineTextSaver(
        remote: LibraryRemoteDatasource(dio: _offlineDio()),
        store: kept,
        clock: () => now,
      );

      // Opened every few days with no connection; the daily re-check
      // fails each time.
      for (var day = 0; day < 5; day++) {
        now = now.add(const Duration(days: 4));
        await offline.keep('e1', pairedWith: 't2');
      }

      final restarted = store();
      await restarted.init();
      expect(restarted.entry('e1')?.lastOpened, now);
    });

    test('a text larger than one may be is not kept', () async {
      final kept = OfflineTextStore(
        directory: () async => directory,
        maxTextBytes: 10,
      );
      await saver(LibraryTestServer(_routes()), kept).keep('e1');
      expect(kept.entry('e1'), isNull);
    });

    test('a broken file is dropped, not shown', () async {
      final kept = store();
      await saver(LibraryTestServer(_routes()), kept).keep('e1');
      final reopened = store();
      await reopened.init();
      await File('${directory.path}/e1.json.gz').writeAsString('not gzip');
      expect(await reopened.read('e1'), isNull);
      expect(reopened.entry('e1'), isNull);
    });
  });

  group('newer versions', () {
    test('a kept text is not fetched again within a day', () async {
      final server = LibraryTestServer(_routes());
      final kept = store();
      final keeper = saver(server, kept);
      await keeper.keep('e1');
      now = now.add(const Duration(hours: 23));
      await keeper.keep('e1');
      expect(server.count('/v2/editions/e1/content'), 1);
      expect(kept.entry('e1')!.lastOpened, now);
    });

    test('a day later the same text is only checked', () async {
      final server = LibraryTestServer(_routes());
      final kept = store();
      final replaced = <String>[];
      final keeper = saver(server, kept, replaced: replaced);
      await keeper.keep('e1');
      now = now.add(const Duration(days: 1, minutes: 1));
      await keeper.keep('e1');
      expect(server.count('/v2/editions/e1/content'), 2);
      expect(replaced, isEmpty);
      expect(kept.entry('e1')!.lastChecked, now);
    });

    test('a changed text replaces the kept one', () async {
      final kept = store();
      final replaced = <String>[];
      await saver(LibraryTestServer(_routes()), kept).keep('e1');
      now = now.add(const Duration(days: 2));
      await saver(
        LibraryTestServer(_routes(original: 'abcDEFghi')),
        kept,
        replaced: replaced,
      ).keep('e1');
      expect(replaced, ['e1']);
      expect((await kept.read('e1'))!.content, 'abcDEFghi');
    });
  });

  test('TextsRepository.isPageOf finds pages of an edition', () {
    const page = 'v1:p:en:text_details:v8:e1::e2:a3:next:20';
    expect(TextsRepository.isPageOf(page, 'e1'), isTrue);
    expect(TextsRepository.isPageOf(page, 'e2'), isTrue);
    expect(TextsRepository.isPageOf(page, 'e3'), isFalse);
    expect(TextsRepository.isPageOf('v1:p:en:other:v8:e1', 'e1'), isFalse);
  });

  group('ReadingPlaceStore', () {
    test('remembers the last verse per text, the most recent kept', () async {
      final storage = _MemoryStorage();
      final places = ReadingPlaceStore(storage: storage, limit: 2);
      await places.remember('e1', 'a1');
      await places.remember('e2', 'b1');
      await places.remember('e1', 'a3');
      await places.remember('e3', 'c1');

      // Read without waiting, from preferences loaded at startup.
      final reopened = ReadingPlaceStore(
        storage: storage,
        readSync: (key) => storage.values[key] as String?,
        limit: 2,
      );
      expect(reopened.isEmpty, isFalse);
      expect(reopened.placeOf('e1'), 'a3');
      expect(reopened.placeOf('e2'), isNull);
      expect(reopened.placeOf('e3'), 'c1');
      expect(ReadingPlaceStore(storage: _MemoryStorage()).isEmpty, isTrue);
      expect(
        jsonDecode(storage.values[ReadingPlaceStore.storageKey] as String),
        {'e1': 'a3', 'e3': 'c1'},
      );
    });
  });
}
