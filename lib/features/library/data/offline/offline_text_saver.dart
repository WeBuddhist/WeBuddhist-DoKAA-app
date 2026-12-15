import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_pecha/core/error/exceptions.dart';
import 'package:flutter_pecha/core/utils/app_logger.dart';
import 'package:flutter_pecha/features/library/data/datasource/library_remote_datasource.dart';
import 'package:flutter_pecha/features/library/data/models/library_license.dart';
import 'package:flutter_pecha/features/library/data/offline/offline_text_store.dart';

/// Keeps the texts a reader opens whole on the phone, with no button to
/// press: after the first page shows, the reader asks for its edition (and
/// a translation layer for its own, paired with the text it is read under)
/// and the whole of it is fetched once, in the background, one text at a
/// time. Opened again online after [recheckAfter], it is fetched again and
/// replaces the one kept when the library's has changed.
///
/// Only texts the app may show are kept ([LibraryLicense.allowed]).
class OfflineTextSaver {
  OfflineTextSaver({
    required LibraryRemoteDatasource remote,
    required OfflineTextStore store,
    this.onReplaced,
    this.recheckAfter = const Duration(days: 1),
    this.pageSize = 500,
    this.maxPages = 1000,
    DateTime Function()? clock,
  }) : _remote = remote,
       _store = store,
       _clock = clock ?? DateTime.now;

  /// Must reach the network: what it fetches is what gets kept.
  final LibraryRemoteDatasource _remote;
  final OfflineTextStore _store;
  final DateTime Function() _clock;
  final _logger = AppLogger('OfflineTextSaver');

  /// Called with an edition whose kept version was just replaced by a newer
  /// one, so pages saved from the old one can be dropped.
  final FutureOr<void> Function(String editionId)? onReplaced;

  /// How long a kept text goes before an online open fetches it again. The
  /// library sends no last-changed date, so it is compared whole.
  final Duration recheckAfter;
  final int pageSize;
  final int maxPages;

  Future<void> _queue = Future.value();
  final Map<String, Future<void>> _pending = {};

  /// Keeps [editionId] on the phone, whole; with [pairedWith] (the edition
  /// it is shown as a translation of) also their alignment. Queued behind
  /// texts asked for before; never throws. A kept text only has its open
  /// recorded, unless it is due for [recheckAfter] or lacks the pair.
  Future<void> keep(String editionId, {String? pairedWith}) {
    if (editionId.isEmpty) return Future.value();
    final pair = pairedWith == editionId ? null : pairedWith;
    final key = '$editionId>${pair ?? ''}';
    return _pending[key] ??= () async {
      final previous = _queue;
      final done = Completer<void>();
      _queue = done.future;
      try {
        await previous;
        await _keep(editionId, pair);
      } catch (e, st) {
        // Tried again the next time it is opened.
        _logger.warning('$editionId not kept for offline reading', e, st);
      } finally {
        done.complete();
        _pending.remove(key);
      }
    }();
  }

  Future<void> _keep(String editionId, String? pairedWith) async {
    await _store.init();
    if (!_store.isAvailable) return;
    final entry = _store.entry(editionId);
    // The open counts before anything that needs the network: a text read
    // only offline must not reach the idle limit while it is being read.
    if (entry != null) await _store.markOpened(editionId);
    final due =
        entry == null || _clock().difference(entry.lastChecked) >= recheckAfter;
    final pairId = pairedWith == null ? null : await _editionIdOf(pairedWith);
    final kept = due ? null : await _store.read(editionId);
    final missingPair =
        pairId != null &&
        kept != null &&
        !(kept.alignments.containsKey('$editionId>$pairId') &&
            kept.alignments.containsKey('$pairId>$editionId'));
    if (!due && kept != null && !missingPair) return;
    if (!due && kept != null) {
      // Kept and fresh: only the pair is fetched.
      await _store.write(
        kept.withAlignments({
          ...kept.alignments,
          ...await _alignments(editionId, pairId!),
        }),
      );
      return;
    }

    final edition = await _remote.fetchEditionJson(editionId);
    final textId = edition['text_id'] as String? ?? '';
    if (textId.isEmpty) return;
    final text = await _remote.fetchTextJson(textId);
    if (!LibraryLicense.allowed.contains(text['license'])) {
      _logger.debug('$editionId is not openly licensed; not kept');
      await _store.remove(editionId);
      return;
    }
    final segments = await _allPages(
      (offset) => _remote.fetchEditionSegmentsJson(
        editionId,
        limit: pageSize,
        offset: offset,
      ),
      (item) => item['id'] as String? ?? '',
    );
    int? start;
    int? end;
    for (final segment in segments) {
      final lines = segment['lines'] as List? ?? const [];
      for (final line in lines.cast<Map<String, dynamic>>()) {
        final from = line['start'] as int? ?? 0;
        final to = line['end'] as int? ?? 0;
        if (start == null || from < start) start = from;
        if (end == null || to > end) end = to;
      }
    }
    final content =
        start == null || end == null
            ? ''
            : await _remote.fetchEditionContent(
              editionId,
              spanStart: start,
              spanEnd: end,
            );
    final yigchungs = await _emptyIfNotFound(
      () => _remote.fetchYigchungsJson(editionId),
    );
    final tableOfContents = await _emptyIfNotFound(
      () => _remote.fetchTableOfContentsJson(editionId),
    );
    // Pairs read before stay; the one on screen now is fetched afresh.
    final previous = await _store.read(editionId);
    final alignments = {
      ...?previous?.alignments,
      if (pairId != null) ...await _alignments(editionId, pairId),
    };
    final result = await _store.write(
      OfflineText(
        editionId: editionId,
        edition: edition,
        text: text,
        segments: segments,
        contentStart: start ?? 0,
        content: content,
        yigchungs: yigchungs,
        tableOfContents: tableOfContents,
        alignments: alignments,
      ),
    );
    _logger.debug('$editionId kept for offline reading: ${result.name}');
    if (result == OfflineWrite.replaced) await onReplaced?.call(editionId);
  }

  /// Both ways round: the reader asks for the pair either way.
  Future<Map<String, List<Map<String, dynamic>>>> _alignments(
    String editionId,
    String pairId,
  ) async {
    Future<List<Map<String, dynamic>>> pairs(String from, String to) =>
        _emptyIfNotFound(
          () => _allPages(
            (offset) => _remote.fetchAlignmentsJson(
              from,
              to,
              limit: pageSize,
              offset: offset,
            ),
            (item) {
              final source = item['source_segment'];
              final target = item['target_segment'];
              return '${source is Map ? source['id'] : ''}>'
                  '${target is Map ? target['id'] : ''}';
            },
          ),
        );
    return {
      '$editionId>$pairId': await pairs(editionId, pairId),
      '$pairId>$editionId': await pairs(pairId, editionId),
    };
  }

  /// [id] as an edition id: reader ids are, but older links name a text.
  Future<String> _editionIdOf(String id) async {
    if (_store.entry(id) != null) return id;
    try {
      await _remote.fetchEditionJson(id);
      return id;
    } catch (e) {
      if (!_isNotFound(e)) rethrow;
    }
    final editions = (await _remote.fetchTextJson(id))['editions'];
    if (editions is List && editions.isNotEmpty && editions.first is String) {
      return editions.first as String;
    }
    return id;
  }

  /// Stops on a page with nothing new, and after [maxPages], so a server
  /// that keeps saying `has_more` without advancing cannot loop it.
  Future<List<Map<String, dynamic>>> _allPages(
    Future<Map<String, dynamic>> Function(int offset) fetchPage,
    String Function(Map<String, dynamic> item) keyOf,
  ) async {
    final items = <Map<String, dynamic>>[];
    final seen = <String>{};
    var offset = 0;
    for (var i = 0; i < maxPages; i++) {
      final page = await fetchPage(offset);
      final pageItems = (page['items'] as List? ?? const [])
          .whereType<Map<String, dynamic>>()
          .toList(growable: false);
      final fresh = pageItems.where((item) => seen.add(keyOf(item))).toList();
      items.addAll(fresh);
      if (page['has_more'] != true || fresh.isEmpty) return items;
      offset += pageItems.length;
    }
    return items;
  }

  static Future<List<Map<String, dynamic>>> _emptyIfNotFound(
    Future<List<Map<String, dynamic>>> Function() load,
  ) async {
    try {
      return await load();
    } catch (e) {
      if (_isNotFound(e)) return const [];
      rethrow;
    }
  }

  static bool _isNotFound(Object error) =>
      error is NotFoundException ||
      (error is DioException && error.response?.statusCode == 404);
}
