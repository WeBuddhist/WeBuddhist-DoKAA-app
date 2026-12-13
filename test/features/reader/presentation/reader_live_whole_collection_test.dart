import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_pecha/core/error/failures.dart';
import 'package:flutter_pecha/core/l10n/generated/app_localizations.dart';
import 'package:flutter_pecha/core/utils/local_storage_service.dart';
import 'package:flutter_pecha/features/reader/data/models/navigation_context.dart';
import 'package:flutter_pecha/features/reader/data/models/secondary_reader_state.dart';
import 'package:flutter_pecha/features/reader/presentation/providers/reader_fonts_provider.dart';
import 'package:flutter_pecha/features/reader/presentation/providers/reader_notifier.dart';
import 'package:flutter_pecha/features/reader/presentation/providers/reader_secondary_content_provider.dart';
import 'package:flutter_pecha/features/reader/presentation/providers/reader_settings_providers.dart';
import 'package:flutter_pecha/features/reader/presentation/providers/reader_whole_text_provider.dart';
import 'package:flutter_pecha/features/reader/presentation/widgets/reader_content/reader_content_part.dart';
import 'package:flutter_pecha/features/reader/presentation/widgets/reader_content/reader_live_follow.dart';
import 'package:flutter_pecha/features/recitation/data/datasource/recitation_live_client.dart';
import 'package:flutter_pecha/features/recitation/presentation/providers/recitation_live_notifier.dart';
import 'package:flutter_pecha/features/texts/data/models/section.dart';
import 'package:flutter_pecha/features/texts/data/models/segment.dart';
import 'package:flutter_pecha/features/texts/data/models/text/reader_response.dart';
import 'package:flutter_pecha/features/texts/data/models/text/toc.dart';
import 'package:flutter_pecha/features/texts/data/models/text_detail.dart';
import 'package:flutter_pecha/features/texts/data/models/translation.dart';
import 'package:flutter_pecha/features/texts/data/repositories/texts_repository.dart';
import 'package:flutter_pecha/features/texts/presentation/providers/texts_provider.dart';
import 'package:flutter_pecha/features/texts/presentation/providers/use_case_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fpdart/fpdart.dart';
import 'package:scrollable_positioned_list/scrollable_positioned_list.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import '../fakes/fake_local_storage.dart';
import '../fakes/fake_reader_settings_datasource.dart';

// A live event's recitation collection is read whole: every text comes in
// once, before the page is drawn, and every verse keeps its row for the
// whole recitation. These are the live follow tests of
// reader_live_follow_test.dart, on that page.

class _FakeChannel implements WebSocketChannel {
  final incoming = StreamController<dynamic>();

  @override
  Stream<dynamic> get stream => incoming.stream;

  @override
  late final WebSocketSink sink = _FakeSink();

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

class _FakeSink implements WebSocketSink {
  @override
  void add(dynamic data) {}

  @override
  Future<void> close([int? closeCode, String? closeReason]) async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

const _sessionInfo =
    '{"type":"session_info","event_id":"ev1","is_operator":false}';

String _position(String text, int verse, {required int revision}) =>
    '{"type":"position","event_id":"ev1","text_id":"$text",'
    '"segment_id":"$text-$verse","revision":$revision,'
    '"round_number":1}';

/// The operator reads the texts of the collection themselves.
class _SameTextAligner implements TextsRepository {
  @override
  Future<String?> alignSegment({
    required String segmentId,
    required String sourceTextId,
    required String targetTextId,
  }) async => null;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

const _pageSize = 20;

TextDetail _detail(String textId) => TextDetail(
  id: textId,
  title: 'Text $textId',
  language: 'en',
  type: 'text',
  groupId: '',
  isPublished: true,
  createdDate: '',
  updatedDate: '',
  publishedDate: '',
  publishedBy: '',
);

/// [params]' verses of a text of [total]: all of them when asked whole
/// (unless [pagesOnly], a library that pages regardless), else a page of
/// [_pageSize] from the anchor, or before it going `previous`.
ReaderResponse _textPage(
  TextDetailsParams params,
  int total, {
  bool pagesOnly = false,
}) {
  final textId = params.textId;
  final whole = params.size == readerWholeTextSize && !pagesOnly;
  final anchor =
      params.segmentId == null
          ? 1
          : int.parse(params.segmentId!.split('-').last);
  final previous = params.direction == 'previous';
  final int first;
  final int last;
  if (whole) {
    first = 1;
    last = total;
  } else {
    last =
        previous
            ? (anchor - 1).clamp(0, total)
            : (anchor + _pageSize - 1).clamp(1, total);
    first = previous ? (last - _pageSize + 1).clamp(1, total) : anchor;
  }
  return ReaderResponse(
    textDetail: _detail(textId),
    content: Toc(
      id: textId,
      textId: textId,
      sections: [
        Section(
          id: textId,
          sectionNumber: 1,
          segments: [
            for (var n = first; n <= last; n++)
              Segment(
                segmentId: '$textId-$n',
                segmentNumber: n,
                content:
                    '$textId verse $n. ${'Om tare tuttare ture soha. ' * 4}',
              ),
          ],
          sections: const [],
        ),
      ],
    ),
    size: whole ? readerWholeTextSize : _pageSize,
    paginationDirection: 'next',
    currentSegmentPosition: first,
    lastSegmentPosition: last,
    totalSegments: total,
  );
}

/// A live collection page and what it fetched.
class _Page {
  _Page(this.live, this.fetches, this.send, this.container);

  final RecitationLiveNotifier live;

  /// Every text request made, in order.
  final List<TextDetailsParams> fetches;

  /// Sends the room's next frame.
  final void Function(String frame) send;
  final ProviderContainer container;

  /// Requests for fewer than a text's every verse: pages.
  List<TextDetailsParams> get pages => [
    for (final f in fetches)
      if (f.size != readerWholeTextSize) f,
  ];

  /// Takes the page away and lets its timers run out.
  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    container.dispose();
    await tester.pump(const Duration(minutes: 2));
  }
}

/// An event's collection of [texts] (id to verse count, in order), opened
/// following the room in person at [verse] of [text]. A text in [delays]
/// comes in after that long, the others after [delay]. A text in
/// [failWhole] fails when asked whole; one in [pagesOnly] is served a page
/// at a time whatever is asked. With [fetchedAhead], the collection is
/// fetched ahead and in before the page opens, as from the event's page.
/// Without [connect], the room sends nothing yet. [onFrame] runs after
/// every frame pumped.
Future<_Page> _pumpCollection(
  WidgetTester tester,
  Map<String, int> texts, {
  required String text,
  required int verse,
  Duration delay = Duration.zero,
  Map<String, Duration> delays = const {},
  Set<String> failWhole = const {},
  Set<String> pagesOnly = const {},
  bool fetchedAhead = false,
  bool connect = true,
  void Function()? onFrame,
}) async {
  final channel = _FakeChannel();
  final live = RecitationLiveNotifier(
    eventId: 'ev1',
    restBaseUrl: 'https://api.example.com/api/v1',
    getToken: () async => 'tok',
    clientFactory: () => RecitationLiveClient(connect: (_) => channel),
    observeLifecycle: false,
  );
  final item = PlanTextItem.sources(
    sources: [
      for (final textId in texts.keys)
        PlanSourceRef(textId: textId, language: 'en'),
    ],
    title: 'Collection',
    language: 'en',
  );
  final ctx = NavigationContext(
    source: NavigationSource.groupRecitationCollection,
    planTextItems: [item],
    currentTextIndex: 0,
    collectionId: 'col1',
    language: 'en',
    eventId: 'ev1',
  );
  final fetches = <TextDetailsParams>[];
  final container = ProviderContainer(
    overrides: [
      localStorageServiceProvider.overrideWithValue(FakeLocalStorage()),
      readerSettingsRemoteDatasourceProvider.overrideWithValue(
        FakeReaderSettingsDatasource(
          languages: const [],
          versions: const {'en': []},
        ),
      ),
      textsRepositoryProvider.overrideWithValue(_SameTextAligner()),
      textDetailsFutureProvider.overrideWith((ref, params) async {
        fetches.add(params);
        final wait = delays[params.textId] ?? delay;
        if (wait > Duration.zero) await Future.delayed(wait);
        if (params.size == readerWholeTextSize &&
            failWhole.contains(params.textId)) {
          return const Left<Failure, ReaderResponse>(
            NetworkFailure('whole text failed'),
          );
        }
        return Right<Failure, ReaderResponse>(
          _textPage(
            params,
            texts[params.textId]!,
            pagesOnly: pagesOnly.contains(params.textId),
          ),
        );
      }),
      recitationLiveProvider.overrideWith((ref, id) => live),
      readerPendingFontsProvider.overrideWithValue(() async {}),
    ],
  );
  final sources = [
    for (final source in item.sources)
      ReaderParams(
        textId: source.textId,
        navigationContext: ctx,
        sourceLanguage: source.language,
      ),
  ];
  if (fetchedAhead) {
    unawaited(
      container.read(readerWholeTextDownloadsProvider).prefetchCollection([
        for (final source in sources)
          (textId: source.textId, language: source.language),
      ]),
    );
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(delays.values.fold(delay, (a, b) => a > b ? a : b) * 4);
  }
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(body: ReaderContentPart(sources: sources)),
      ),
    ),
  );
  await _settle(tester, onFrame: onFrame);
  if (connect) {
    channel.incoming.add(_sessionInfo);
    channel.incoming.add(_position(text, verse, revision: 1));
    await _settle(tester, onFrame: onFrame);
  }
  return _Page(live, fetches, channel.incoming.add, container);
}

Future<void> _settle(WidgetTester tester, {void Function()? onFrame}) async {
  for (var i = 0; i < 12; i++) {
    await tester.pump(const Duration(milliseconds: 150));
    onFrame?.call();
  }
}

/// Where the line holding [text] shows: its middle as a fraction of the
/// list's height. Null while no list shows, -1 when that line is off screen.
double? _shownAt(WidgetTester tester, String text) {
  final list = find.byType(ScrollablePositionedList);
  if (list.evaluate().isEmpty) return null;
  final shown = tester.widget<AnimatedOpacity>(
    find.ancestor(of: list, matching: find.byType(AnimatedOpacity)).first,
  );
  if (shown.opacity == 0) return null;
  final line = find.textContaining(text);
  if (line.evaluate().isEmpty) return -1;
  final area = tester.getRect(list);
  final middle = tester.getRect(line.first).center.dy;
  if (middle < area.top || middle > area.bottom) return -1;
  return (middle - area.top) / area.height;
}

int? _listRows(WidgetTester tester) {
  final list = find.byType(ScrollablePositionedList);
  if (list.evaluate().isEmpty) return null;
  return tester.widget<ScrollablePositionedList>(list).itemCount;
}

/// The lines on screen, each as (text, verse), in list order.
List<(String, int)> _shownLines(WidgetTester tester) {
  final list = find.byType(ScrollablePositionedList);
  if (list.evaluate().isEmpty) return const [];
  final area = tester.getRect(list);
  final shown = <(double, String, int)>[];
  for (final line in find.byType(RichText).evaluate()) {
    final plain = (line.widget as RichText).text.toPlainText();
    final verse = RegExp(r'([A-Z]) verse (\d+)\.').firstMatch(plain);
    if (verse == null) continue;
    final rect = tester.getRect(find.byWidget(line.widget).first);
    if (rect.bottom <= area.top || rect.top >= area.bottom) continue;
    shown.add((rect.top, verse.group(1)!, int.parse(verse.group(2)!)));
  }
  shown.sort((a, b) => a.$1.compareTo(b.$1));
  return [for (final (_, text, verse) in shown) (text, verse)];
}

void main() {
  const five = {'A': 60, 'B': 25, 'C': 90, 'D': 40, 'E': 100};
  const fiveRows = 60 + 25 + 90 + 40 + 100;

  group('a live collection read whole', () {
    testWidgets('opens at the live verse in the fourth text, nothing paged', (
      tester,
    ) async {
      final shown = <double?>[];
      final page = await _pumpCollection(
        tester,
        five,
        text: 'D',
        verse: 30,
        delay: const Duration(milliseconds: 300),
        onFrame: () => shown.add(_shownAt(tester, 'D verse 30.')),
      );
      await _settle(
        tester,
        onFrame: () => shown.add(_shownAt(tester, 'D verse 30.')),
      );
      // Every frame that shows the list shows the live verse ⅓ down.
      final visible = shown.whereType<double>().toList();
      expect(visible, isNotEmpty);
      for (final at in visible) {
        expect(at, closeTo(liveHoldFraction, 0.1));
      }
      // Each text once, whole; never a page.
      expect(page.pages, isEmpty);
      expect({for (final f in page.fetches) f.textId}, five.keys.toSet());
      expect(page.fetches, hasLength(five.length));
      // Every verse has its row, with each text's title.
      expect(_listRows(tester), greaterThanOrEqualTo(fiveRows));
      await page.close(tester);
    });

    testWidgets('the room reads on through three texts and back to the first: '
        'the rows never change and nothing is fetched', (tester) async {
      final page = await _pumpCollection(tester, five, text: 'D', verse: 30);
      final rows = _listRows(tester);
      final fetched = page.fetches.length;
      var revision = 10;
      var previous = 'D';
      for (final (text, verse) in [
        for (var v = 31; v <= 40; v++) ('D', v),
        for (var v = 1; v <= 5; v++) ('E', v),
        // After a break, back to the first text.
        ('A', 30),
        ('A', 31),
        // And far ahead again.
        ('E', 90),
        ('E', 91),
      ]) {
        page.send(_position(text, verse, revision: revision++));
        await _settle(tester);
        // Into another text, its title goes to the top first, as with any
        // section jump; within a text the verse is held ⅓ down.
        if (text == previous) {
          expect(
            _shownAt(tester, '$text verse $verse.'),
            closeTo(liveHoldFraction, 0.15),
            reason: '$text-$verse',
          );
        }
        previous = text;
        expect(_listRows(tester), rows);
      }
      expect(page.fetches.length, fetched);
      expect(page.live.state.isFollowing, isTrue);
      await page.close(tester);
    });

    testWidgets('shows how many texts are in while they come', (tester) async {
      final page = await _pumpCollection(
        tester,
        five,
        text: 'A',
        verse: 5,
        delays: const {'C': Duration(seconds: 6)},
      );
      expect(find.textContaining('4 / 5'), findsOneWidget);
      expect(find.byType(ScrollablePositionedList), findsNothing);
      await tester.pump(const Duration(seconds: 6));
      await _settle(tester);
      expect(find.textContaining('4 / 5'), findsNothing);
      expect(find.byType(ScrollablePositionedList), findsOneWidget);
      await page.close(tester);
    });

    testWidgets('a text that fails whole is read in pages and followed', (
      tester,
    ) async {
      final page = await _pumpCollection(
        tester,
        five,
        text: 'C',
        verse: 70,
        failWhole: const {'C'},
        delay: const Duration(milliseconds: 200),
      );
      await _settle(tester);
      expect(_shownAt(tester, 'C verse 70.'), closeTo(liveHoldFraction, 0.15));
      expect({for (final p in page.pages) p.textId}, {'C'});
      page.send(_position('C', 71, revision: 5));
      await _settle(tester);
      expect(_shownAt(tester, 'C verse 71.'), closeTo(liveHoldFraction, 0.15));
      await page.close(tester);
    });

    testWidgets('a library that pages whatever is asked is followed in pages', (
      tester,
    ) async {
      final page = await _pumpCollection(
        tester,
        const {'B': 25, 'E': 100},
        text: 'E',
        verse: 50,
        pagesOnly: const {'E'},
        delay: const Duration(milliseconds: 200),
      );
      await _settle(tester);
      expect(_shownAt(tester, 'E verse 50.'), closeTo(liveHoldFraction, 0.15));
      expect(page.live.state.isFollowing, isTrue);
      await page.close(tester);
    });

    testWidgets(
      'a text still coming in after the wait goes in without moving the page',
      (tester) async {
        final page = await _pumpCollection(
          tester,
          five,
          text: 'A',
          verse: 10,
          delays: const {'E': Duration(seconds: 60)},
        );
        await tester.pump(readerLiveCollectionWait);
        await _settle(tester);
        expect(
          _shownAt(tester, 'A verse 10.'),
          closeTo(liveHoldFraction, 0.15),
        );
        final before = _listRows(tester)!;
        final moves = <double?>[];
        for (var i = 0; i < 200; i++) {
          await tester.pump(const Duration(milliseconds: 100));
          moves.add(_shownAt(tester, 'A verse 10.'));
        }
        expect(_listRows(tester), greaterThan(before));
        for (final at in moves) {
          expect(at, closeTo(liveHoldFraction, 0.15));
        }
        expect(page.live.state.isFollowing, isTrue);
        page.send(_position('E', 40, revision: 9));
        await _settle(tester);
        page.send(_position('E', 41, revision: 10));
        await _settle(tester);
        expect(
          _shownAt(tester, 'E verse 41.'),
          closeTo(liveHoldFraction, 0.15),
        );
        await page.close(tester);
      },
    );

    testWidgets('fetched ahead, the page opens from memory', (tester) async {
      final page = await _pumpCollection(
        tester,
        five,
        text: 'B',
        verse: 12,
        delay: const Duration(milliseconds: 500),
        fetchedAhead: true,
      );
      // Each text once: fetched ahead, then read from memory.
      expect(page.fetches, hasLength(five.length));
      expect(page.pages, isEmpty);
      expect(_shownAt(tester, 'B verse 12.'), closeTo(liveHoldFraction, 0.15));
      await page.close(tester);
    });

    for (final (way, drag) in [('up', 600.0), ('down', -600.0)]) {
      testWidgets(
        'scrolled $way while the room went back two texts, Live lands once',
        (tester) async {
          final page = await _pumpCollection(
            tester,
            five,
            text: 'E',
            verse: 50,
          );
          final list = find.byType(ScrollablePositionedList);
          for (var i = 0; i < 4; i++) {
            final finger = await tester.startGesture(tester.getCenter(list));
            for (var step = 0; step < 10; step++) {
              await finger.moveBy(Offset(0, drag / 10));
              await tester.pump(const Duration(milliseconds: 16));
            }
            await tester.pump(const Duration(milliseconds: 300));
            await finger.up();
            await tester.pump(const Duration(milliseconds: 100));
          }
          expect(page.live.state.followMode, RecitationLiveFollowMode.paused);
          page.send(_position('C', 20, revision: 40));
          await tester.pump(const Duration(seconds: 1));

          page.live.resumeFollowing();
          var landed = 0;
          final after = <String>[];
          for (var i = 0; i < 40; i++) {
            await tester.pump(const Duration(milliseconds: 100));
            final at = _shownAt(tester, 'C verse 20.');
            final near = at != null && (at - liveHoldFraction).abs() < 0.15;
            if (near) landed++;
            // Once there, it stays there.
            if (landed >= 3 && !near) after.add('frame $i: $at');
          }
          expect(landed, greaterThanOrEqualTo(3));
          expect(after, isEmpty);
          expect(page.live.state.isFollowing, isTrue);
          await page.close(tester);
        },
      );
    }
  });

  group('which live texts are read whole', () {
    NavigationContext day(
      NavigationSource source, {
      bool online = false,
      String? eventId = 'ev1',
    }) => NavigationContext(
      source: source,
      planTextItems: [
        PlanTextItem.sourceReference(textId: 'A', title: 'A'),
        // Picked verses only: read in pages, as any task.
        PlanTextItem.sourceReference(
          textId: 'B',
          title: 'B',
          segmentIds: const ['B-3', 'B-4'],
        ),
        PlanTextItem.sources(
          title: 'C and A',
          sources: const [
            PlanSourceRef(textId: 'C', language: 'bo'),
            PlanSourceRef(textId: 'A'),
          ],
        ),
      ],
      currentTextIndex: 0,
      language: 'en',
      eventId: eventId,
      isOnlineAttendee: online,
    );

    test('a day of a live series or plan, and a live collection', () {
      for (final source in [
        NavigationSource.plan,
        NavigationSource.groupRecitationCollection,
      ]) {
        expect(readsWholeText(day(source), restricted: false), isTrue);
        expect(readsWholeText(day(source), restricted: true), isFalse);
        expect(
          readsWholeText(day(source, online: true), restricted: false),
          isFalse,
          reason: 'followed online, under the stream',
        );
        expect(
          readsWholeText(day(source, eventId: null), restricted: false),
          isFalse,
          reason: 'not an event',
        );
      }
      expect(
        readsWholeText(day(NavigationSource.normal), restricted: false),
        isFalse,
      );
    });

    test("a live day's texts are fetched ahead once each, not picked ones", () {
      expect(wholeTextsOf(day(NavigationSource.plan)), [
        (textId: 'A', language: 'en'),
        (textId: 'C', language: 'bo'),
      ]);
    });
  });

  group('whole-text downloads', () {
    test('a few at a time, a waiting reader first', () async {
      final started = <String>[];
      final gates = <String, Completer<void>>{};
      final container = ProviderContainer(
        overrides: [
          textDetailsFutureProvider.overrideWith((ref, params) async {
            started.add(params.textId);
            await (gates[params.textId] = Completer<void>()).future;
            return Right<Failure, ReaderResponse>(_textPage(params, 10));
          }),
        ],
      );
      addTearDown(container.dispose);
      final downloads = container.read(readerWholeTextDownloadsProvider);
      final ahead = [
        for (final id in ['A', 'B', 'C', 'D', 'E'])
          downloads.fetch(wholeTextParams(textId: id), urgent: false),
      ];
      final waiting = downloads.fetch(wholeTextParams(textId: 'F'));
      // A reader now waits for E, fetched ahead and not started yet.
      final e = downloads.fetch(wholeTextParams(textId: 'E'));
      await Future<void>.delayed(Duration.zero);
      expect(started, ['A', 'B', 'C']);
      gates['A']!.complete();
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);
      expect(started, ['A', 'B', 'C', 'F']);
      gates['B']!.complete();
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);
      expect(started, ['A', 'B', 'C', 'F', 'E']);
      for (final id in ['C', 'F', 'E']) {
        gates[id]!.complete();
      }
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);
      gates['D']!.complete();
      final all = await Future.wait([...ahead, waiting, e]);
      expect(all.every(isWholeText), isTrue);
      expect(started, ['A', 'B', 'C', 'F', 'E', 'D']);
      // In memory now: no request.
      await downloads.fetch(wholeTextParams(textId: 'A'));
      expect(started, hasLength(6));
    });

    test('a failed text is asked for again next time', () async {
      var calls = 0;
      final container = ProviderContainer(
        overrides: [
          textDetailsFutureProvider.overrideWith((ref, params) async {
            calls++;
            if (calls == 1) {
              return const Left<Failure, ReaderResponse>(
                NetworkFailure('offline'),
              );
            }
            return Right<Failure, ReaderResponse>(_textPage(params, 10));
          }),
        ],
      );
      addTearDown(container.dispose);
      final downloads = container.read(readerWholeTextDownloadsProvider);
      await expectLater(
        downloads.fetch(wholeTextParams(textId: 'A')),
        throwsException,
      );
      final response = await downloads.fetch(wholeTextParams(textId: 'A'));
      expect(isWholeText(response), isTrue);
      expect(calls, 2);
    });

    test('the translation of a text read whole comes whole', () async {
      final asked = <TextDetailsParams>[];
      final container = ProviderContainer(
        overrides: [
          textDetailsFutureProvider.overrideWith((ref, params) async {
            asked.add(params);
            return Right<Failure, ReaderResponse>(
              ReaderResponse(
                textDetail: _detail('E1'),
                content: Toc(
                  id: 'E1',
                  textId: 'T1',
                  sections: [
                    Section(
                      id: 'E1',
                      sectionNumber: 1,
                      segments: [
                        for (var n = 1; n <= 50; n++)
                          Segment(
                            segmentId: 'e$n',
                            segmentNumber: n,
                            translation: Translation(
                              textId: 'E1',
                              language: 'en',
                              content: 'line $n',
                            ),
                          ),
                      ],
                      sections: const [],
                    ),
                  ],
                ),
                size: params.size ?? 20,
                paginationDirection: 'next',
                currentSegmentPosition: 1,
                lastSegmentPosition: 50,
                totalSegments: 50,
              ),
            );
          }),
        ],
      );
      addTearDown(container.dispose);
      container.read(readerWholeTextDownloadsProvider).hold('T1');
      const key = SecondaryReaderKey(
        textId: 'T1',
        versionId: 'E1',
        initialSegmentId: 's30',
      );
      final sub = container.listen(secondaryReaderProvider(key), (_, __) {});
      addTearDown(sub.close);
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);
      final state = container.read(secondaryReaderProvider(key));
      expect(asked, hasLength(1));
      expect(asked.single.size, readerWholeTextSize);
      expect(asked.single.segmentId, isNull);
      expect(state.loadedSegments, hasLength(50));
      expect(state.hasNextPage, isFalse);
      expect(state.hasPreviousPage, isFalse);
    });
  });

  group('reading away from the room and back across a whole collection', () {
    // What people do during a live recitation, on a collection read whole:
    // scroll off to read on their own, tap a verse, tap Live to come back,
    // while the room reads on, skips, goes back, or jumps between texts.
    // Downloads are fast or slow; now and then a text fails whole, is
    // served in pages, or comes in only after the page is drawn. Every
    // frame is checked ([_visitAwayWhole]). LIVE_FUZZ_SEEDS adds that many
    // more seeds from LIVE_FUZZ_FROM, as in reader_live_follow_test.dart.
    const extra = int.fromEnvironment('LIVE_FUZZ_SEEDS');
    const from = int.fromEnvironment('LIVE_FUZZ_FROM', defaultValue: 100);
    for (final seed in [
      1,
      2,
      3,
      4,
      5,
      6,
      7,
      8,
      for (var s = from; s < from + extra; s++) s,
    ]) {
      testWidgets('seed $seed', (tester) async {
        final problems = await _visitAwayWhole(tester, seed);
        expect(problems, isEmpty);
      });
    }
  });

  group('reading away and back across a whole collection on other screens', () {
    const screens = <(String, Size, double)>[
      ('small phone', Size(750, 1334), 2),
      ('tall phone', Size(1179, 2556), 3),
      ('tablet', Size(2048, 2732), 2),
    ];
    const scales = [1.0, 1.4, 2.0];
    const extra = int.fromEnvironment(
      'LIVE_FUZZ_SCREEN_SEEDS',
      defaultValue: 3,
    );
    for (final (name, size, ratio) in screens) {
      for (final scale in scales) {
        for (var seed = 1; seed <= extra; seed++) {
          testWidgets('$name, text x$scale, seed $seed', (tester) async {
            tester.view.physicalSize = size;
            tester.view.devicePixelRatio = ratio;
            tester.platformDispatcher.textScaleFactorTestValue = scale;
            addTearDown(tester.view.reset);
            addTearDown(
              tester.platformDispatcher.clearTextScaleFactorTestValue,
            );
            final problems = await _visitAwayWhole(tester, seed * 31 + 7);
            expect(problems, isEmpty);
          });
        }
      }
    }
  });
}

/// One seeded visit to a live collection read whole. Returns what went
/// wrong, frame by frame:
/// - on the way back to the room after Live, a page outside where it was
///   and where the room is (past the live verse), or no landing in time
/// - once back, a page away from the live verse and the ones it just left
/// - paused and at rest, the page moving by itself
/// - following stopping with no touch
/// - with every text in whole and on time: a row added or taken away once
///   the page is drawn, or any page of 20 fetched.
Future<List<String>> _visitAwayWhole(WidgetTester tester, int seed) async {
  final random = math.Random(seed);
  final layouts = <Map<String, int>>[
    const {'E': 100},
    const {'B': 20, 'E': 100},
    const {'A': 60, 'B': 25, 'C': 90, 'D': 40, 'E': 100},
    {
      for (final id in ['A', 'B', 'C', 'D', 'E', 'F', 'G', 'H', 'I', 'J'])
        id: 12 + random.nextInt(90),
    },
  ];
  final texts = layouts[random.nextInt(layouts.length)];
  final order = texts.keys.toList();
  // Each text's first verse as a place in the whole collection.
  final offsets = <String, int>{};
  var total = 0;
  for (final id in order) {
    offsets[id] = total;
    total += texts[id]!;
  }
  int place(String text, int verse) => offsets[text]! + verse;
  (String, int) verseAt(int at) {
    for (final id in order.reversed) {
      if (at > offsets[id]!) return (id, at - offsets[id]!);
    }
    return (order.first, 1);
  }

  const delays = [0, 150, 400, 900, 2000];
  final base = delays[random.nextInt(delays.length)];
  final textDelays = {
    for (final id in order)
      id: Duration(milliseconds: (base * (0.5 + random.nextDouble())).round()),
  };
  // Mostly every text in whole and on time; else one goes wrong.
  final trouble = random.nextInt(10);
  final troubled = order[random.nextInt(order.length)];
  final failWhole = trouble == 7 ? {troubled} : <String>{};
  final pagesOnly = trouble == 8 ? {troubled} : <String>{};
  final late = trouble == 9 && order.length > 1 ? troubled : null;
  if (late != null) {
    textDelays[late] =
        readerLiveCollectionWait +
        Duration(milliseconds: 2000 + random.nextInt(8000));
  }
  final clean = failWhole.isEmpty && pagesOnly.isEmpty && late == null;
  var lateIn = late == null;
  final lateAt = late == null ? null : textDelays[late];

  var live = verseAtStart(
    random,
    total,
    late == null ? null : (offsets[late]!, texts[late]!),
  );
  var revision = 5000;
  final (startText, startVerse) = verseAt(live);
  final page = await _pumpCollection(
    tester,
    texts,
    text: startText,
    verse: startVerse,
    delays: textDelays,
    failWhole: failWhole,
    pagesOnly: pagesOnly,
  );
  final notifier = page.live;
  final list = find.byType(ScrollablePositionedList);
  final problems = <String>[];
  final log = <String>[
    '${order.join()} delay $base live $startText-$startVerse'
        '${failWhole.isNotEmpty ? ' fails whole $troubled' : ''}'
        '${pagesOnly.isNotEmpty ? ' pages only $troubled' : ''}'
        '${late != null ? ' late $late' : ''}',
  ];
  // Fake time passed since open, in frames of 100 ms: the late text comes
  // in at [lateAt].
  var elapsed = const Duration(milliseconds: 1800 * 2);
  // Many slow texts come in a few at a time: the page shows how many are
  // in until all are, then draws.
  final drawnBy = readerLiveCollectionWait + const Duration(seconds: 3);
  while (list.evaluate().isEmpty && elapsed < drawnBy) {
    await tester.pump(const Duration(milliseconds: 500));
    elapsed += const Duration(milliseconds: 500);
  }
  await _settle(tester);
  elapsed += const Duration(milliseconds: 1800);
  var clock = 0;
  final left = <(int, int)>[];
  int? low, high, setOff;
  var atLive = 0;
  int? titleOf;
  var touchedAt = -1000;
  String? restAt;
  var wasFollowing = notifier.state.isFollowing;
  int? rows = _listRows(tester);
  final fetchedAtOpen = page.fetches.length;

  void problem(String what) {
    if (problems.length < 6) {
      problems.add('seed $seed, frame $clock: $what (${log.join(', ')})');
    }
  }

  List<int> shownPlaces() =>
      [for (final (text, verse) in _shownLines(tester)) place(text, verse)]
        ..sort();

  String? topLine() {
    final lines = _shownLines(tester);
    if (lines.isEmpty) return null;
    return '${lines.first.$1}-${lines.first.$2}';
  }

  void check() {
    if (clean) {
      final now = _listRows(tester);
      if (rows == null) {
        rows = now;
      } else if (now != rows) {
        problem('rows changed, $rows to $now');
        rows = now;
      }
    }
    final following = notifier.state.isFollowing;
    if (wasFollowing && !following && clock - touchedAt > 3) {
      problem('following stopped with no touch');
    }
    wasFollowing = following;
    final shown = shownPlaces();
    if (!following) {
      atLive = 0;
      if (clock - touchedAt < 30) return;
      final top = topLine();
      restAt ??= top;
      if (top != null && top != restAt) {
        problem('paused page moved by itself, $restAt to $top');
        restAt = top;
      }
      return;
    }
    String name(int at) {
      final (text, verse) = verseAt(at);
      return '$text-$verse';
    }

    if (setOff != null) {
      if (shown.isNotEmpty &&
          (shown.first > high! + 8 || shown.last < low! - 8)) {
        problem(
          'on the way back to ${name(live)} (from ${name(low!)}–'
          '${name(high!)}): ${name(shown.first)}–${name(shown.last)}',
        );
      }
      final reach = math.max(10, shown.length);
      // A text read in pages before the live one has only its loaded pages
      // above it: its last loaded verse sits by the live text's title.
      final liveText = verseAt(live).$1;
      final near =
          shown.any((v) => (v - live).abs() <= 2) &&
          shown.every(
            (v) =>
                (v - live).abs() <= reach ||
                (verseAt(v).$1 != liveText &&
                    (failWhole.contains(verseAt(v).$1) ||
                        pagesOnly.contains(verseAt(v).$1))),
          );
      // A jump into another text on the way back lands on its title, as any
      // section jump does, until the room reads on within it.
      final atTitle =
          titleOf != null &&
          shown.any((v) => (v - titleOf!).abs() <= 2) &&
          shown.every((v) => (v - titleOf!).abs() <= reach);
      atLive = near || atTitle ? atLive + 1 : 0;
      if (atLive >= 3) {
        setOff = null;
        left.clear();
      } else if (clock - setOff! > 40 + base ~/ 50) {
        problem(
          'never got back to ${name(live)}: '
          '${shown.map(name).join(' ')}',
        );
        setOff = null;
        left.clear();
      }
      return;
    }
    if (shown.isEmpty) return;
    final lately = [
      for (final (verse, at) in left)
        if (clock - at <= 40) verse,
      live,
      if (titleOf != null) titleOf!,
    ];
    final passing = [
      for (final (verse, at) in left)
        if (clock - math.max(at, touchedAt) <= 6 + base ~/ 100 &&
            clock - at <= 40)
          (math.min(verse, live) - 3, math.max(verse, live) + 3),
    ];
    if (!shown.any((v) => lately.any((l) => (v - l).abs() <= 3)) &&
        !shown.every((v) => passing.any((r) => v >= r.$1 && v <= r.$2))) {
      problem(
        'following ${name(live)} but showing '
        '${name(shown.first)}–${name(shown.last)}',
      );
    }
  }

  Future<void> frames(int n) async {
    for (var i = 0; i < n; i++) {
      await tester.pump(const Duration(milliseconds: 100));
      elapsed += const Duration(milliseconds: 100);
      // Its download may wait its turn behind slow ones before it starts.
      if (!lateIn && elapsed >= lateAt! + const Duration(seconds: 15)) {
        lateIn = true;
        log.add('$late in');
      }
      clock++;
      check();
    }
  }

  /// A verse of a text the page has, whole or in pages.
  bool available(int at) => lateIn || verseAt(at).$1 != late;

  void moveRoom(int to) {
    to = to.clamp(1, total);
    if (!available(to)) return;
    left.add((live, clock));
    final from = verseAt(live).$1;
    live = to;
    revision++;
    final (text, verse) = verseAt(live);
    // Into another text, its title goes to the top (a section jump), and
    // its first verses show until the room reads on within it.
    // Reading on within it, the page runs down from the title to the verse;
    // into a third text, it leaves the last title for the next one.
    if (titleOf != null) left.add((titleOf!, clock));
    titleOf = text == from ? null : place(text, 1);
    // On its way to the title the page passes the verses between it and the
    // verse: a far scroll's incoming list runs some way to its place (on a
    // tablet's short lines, a score of verses), and in a text read in pages
    // the page at the verse can come in first.
    if (titleOf != null) left.add((titleOf!, clock));
    page.send(_position(text, verse, revision: revision));
    log.add('room $text-$verse');
    if (setOff != null) {
      // On the way back, the room's jump into another text sends the page
      // to that text's title first.
      low = math.min(low!, titleOf ?? live);
      high = math.max(high!, live);
    }
  }

  Future<void> drag() async {
    final dy =
        (random.nextBool() ? 1 : -1) * (150 + random.nextInt(2400)).toDouble();
    final fling = random.nextBool();
    log.add('${fling ? 'fling' : 'drag'} ${dy.round()}');
    touchedAt = clock;
    restAt = null;
    setOff = null;
    final finger = await tester.startGesture(tester.getCenter(list));
    for (var i = 0; i < 8; i++) {
      await finger.moveBy(Offset(0, dy / 8));
      await tester.pump(Duration(milliseconds: fling ? 8 : 30));
    }
    if (!fling) await tester.pump(const Duration(milliseconds: 300));
    await finger.up();
    touchedAt = clock;
  }

  Future<void> tapVerse() async {
    final lines =
        find.byType(RichText).evaluate().where((line) {
          final plain = (line.widget as RichText).text.toPlainText();
          if (!RegExp(r'[A-Z] verse \d+\.').hasMatch(plain)) return false;
          final rect = tester.getRect(find.byWidget(line.widget).first);
          final area = tester.getRect(list);
          return rect.center.dy > area.top + 20 &&
              rect.center.dy < area.bottom - 20;
        }).toList();
    if (lines.isEmpty) return;
    log.add('tap verse');
    touchedAt = clock;
    restAt = null;
    if (setOff != null) setOff = clock;
    await tester.tapAt(
      tester.getCenter(find.byWidget(lines[lines.length ~/ 2].widget).first),
    );
    touchedAt = clock;
  }

  void rejoin() {
    final shown = shownPlaces();
    log.add('Live');
    low = shown.isEmpty ? 1 : math.min(shown.first, live);
    high = shown.isEmpty ? live : math.max(shown.last, live);
    // Rejoining goes to the room's verse: a title only stands in for it
    // after a jump into another text on the way back.
    titleOf = null;
    setOff = clock;
    atLive = 0;
    restAt = null;
    notifier.resumeFollowing();
  }

  int roomTarget() {
    final r = random.nextInt(100);
    return switch (r) {
      < 68 => live + 1,
      < 80 => live + 2 + random.nextInt(4),
      < 88 => live - (1 + random.nextInt(3)),
      // A jump anywhere in the collection: another text, far ahead or back.
      < 95 => 1 + random.nextInt(total),
      // The start of a text, as after a break.
      _ => offsets[order[random.nextInt(order.length)]]! + 1,
    };
  }

  if (list.evaluate().isEmpty) {
    problem('no page after $elapsed');
    await page.close(tester);
    return problems;
  }
  await frames(10);
  for (var step = 0; step < 16; step++) {
    final r = random.nextInt(100);
    if (notifier.state.isFollowing) {
      if (r < 50) {
        moveRoom(roomTarget());
        await frames(2 + random.nextInt(15));
      } else if (r < 88) {
        await drag();
        await frames(5 + random.nextInt(30));
      } else {
        await tapVerse();
        await frames(5 + random.nextInt(10));
      }
    } else {
      if (r < 40) {
        for (var i = 1 + random.nextInt(4); i > 0; i--) {
          moveRoom(roomTarget());
          await frames(2 + random.nextInt(10));
        }
      } else if (r < 55) {
        await drag();
        await frames(5 + random.nextInt(30));
      } else {
        rejoin();
        await frames(5 + random.nextInt(50));
      }
    }
  }
  if (!notifier.state.isFollowing) rejoin();
  await frames(60 + base ~/ 50);
  if (setOff != null) problem('never got back to the room at the end');
  if (clean) {
    if (page.pages.isNotEmpty) {
      problem('pages fetched: ${page.pages.map((p) => p.textId).toSet()}');
    }
    if (page.fetches.length != fetchedAtOpen) {
      problem('fetched after open: ${page.fetches.length - fetchedAtOpen}');
    }
  }
  await page.close(tester);
  return problems;
}

/// Where the room is when the page opens: anywhere, but not in the text
/// still coming in ([late], its first place and length).
int verseAtStart(math.Random random, int total, (int, int)? late) {
  while (true) {
    final at = 1 + random.nextInt(total);
    if (late == null || at <= late.$1 || at > late.$1 + late.$2) return at;
  }
}
