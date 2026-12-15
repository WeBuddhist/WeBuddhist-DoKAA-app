import 'dart:math' as math;

import 'package:dio/dio.dart';

import 'package:flutter_pecha/core/error/exceptions.dart';

import 'package:flutter_pecha/features/library/data/datasource/library_remote_datasource.dart';
import 'package:flutter_pecha/features/library/data/models/library_alignment.dart';
import 'package:flutter_pecha/features/library/data/models/library_edition.dart';
import 'package:flutter_pecha/features/library/data/models/library_segment.dart';
import 'package:flutter_pecha/features/library/data/models/library_text.dart';
import 'package:flutter_pecha/features/library/data/models/library_toc.dart';
import 'package:flutter_pecha/features/library/data/models/library_yigchung.dart';
import 'package:flutter_pecha/features/library/data/offline/offline_text_store.dart';

/// The library API, answered from the phone for the editions kept there
/// ([OfflineTextStore]): their edition, text, verses, content, marks, table
/// of contents and alignments. A kept edition is read from the phone first,
/// online too, so it opens without waiting on the network; the reader
/// fetches it again in the background once a day ([OfflineTextSaver]).
/// Anything not kept goes to the network as before.
///
/// The `...Json` methods always go to the network: they are what the
/// saver keeps.
class OfflineLibraryDatasource extends LibraryRemoteDatasource {
  OfflineLibraryDatasource({
    required super.dio,
    required OfflineTextStore store,
  }) : _store = store;

  final OfflineTextStore _store;

  @override
  Future<LibraryEdition> fetchEdition(String editionId) async {
    final kept = await _store.read(editionId);
    if (kept != null) return LibraryEdition.fromJson(kept.edition);
    // Older links and the reader pass a text id here first and fall back
    // to the text's main edition on a 404.
    final keptId = _store.editionOfText(editionId);
    final ofText = keptId == null ? null : await _store.read(keptId);
    if (ofText == null) return super.fetchEdition(editionId);
    // The kept edition is the one that fallback picks: answer as the
    // server would, with no network.
    if (LibraryText.fromJson(ofText.text).primaryEditionId == keptId) {
      throw NotFoundException('Edition $editionId not found');
    }
    // Another edition of the text was kept. Online the fallback still
    // picks the main edition; offline the kept one opens.
    try {
      return await super.fetchEdition(editionId);
    } catch (e) {
      if (_isNotFound(e)) rethrow;
      return LibraryEdition.fromJson(ofText.edition);
    }
  }

  static bool _isNotFound(Object error) =>
      error is NotFoundException ||
      (error is DioException && error.response?.statusCode == 404);

  @override
  Future<LibraryText> fetchText(String textId) async {
    await _store.init();
    final editionId = _store.editionOfText(textId);
    final kept = editionId == null ? null : await _store.read(editionId);
    if (kept != null) return LibraryText.fromJson(kept.text);
    return super.fetchText(textId);
  }

  @override
  Future<LibrarySegmentPage> fetchEditionSegments(
    String editionId, {
    int limit = 500,
    int offset = 0,
  }) async {
    final kept = await _store.read(editionId);
    if (kept == null) {
      return super.fetchEditionSegments(
        editionId,
        limit: limit,
        offset: offset,
      );
    }
    final all = kept.parsedSegments;
    final start = math.min(offset, all.length);
    final end = math.min(start + limit, all.length);
    return LibrarySegmentPage(
      items: all.sublist(start, end),
      hasMore: end < all.length,
      offset: offset,
      limit: limit,
    );
  }

  @override
  Future<String> fetchEditionContent(
    String editionId, {
    required int spanStart,
    required int spanEnd,
  }) async {
    final kept = await _store.read(editionId);
    final content = kept?.contentBetween(spanStart, spanEnd);
    if (content != null) return content;
    return super.fetchEditionContent(
      editionId,
      spanStart: spanStart,
      spanEnd: spanEnd,
    );
  }

  @override
  Future<List<LibraryYigchung>> fetchYigchungs(String editionId) async {
    final kept = await _store.read(editionId);
    if (kept == null) return super.fetchYigchungs(editionId);
    return kept.yigchungs.map(LibraryYigchung.fromJson).toList(growable: false);
  }

  @override
  Future<List<LibraryTableOfContents>> fetchTableOfContents(
    String editionId,
  ) async {
    final kept = await _store.read(editionId);
    if (kept == null) return super.fetchTableOfContents(editionId);
    return kept.tableOfContents
        .map(LibraryTableOfContents.fromJson)
        .toList(growable: false);
  }

  /// From either edition's file: the translation keeps the pair it was read
  /// with, both ways round.
  @override
  Future<LibraryAlignmentPage> fetchAlignments(
    String sourceEditionId,
    String targetEditionId, {
    int limit = 500,
    int offset = 0,
  }) async {
    final key = '$sourceEditionId>$targetEditionId';
    for (final id in [sourceEditionId, targetEditionId]) {
      final pairs = (await _store.read(id))?.alignments[key];
      if (pairs == null) continue;
      final start = math.min(offset, pairs.length);
      final end = math.min(start + limit, pairs.length);
      return LibraryAlignmentPage.fromJson({
        'items': pairs.sublist(start, end),
        'has_more': end < pairs.length,
        'offset': offset,
        'limit': limit,
      });
    }
    return super.fetchAlignments(
      sourceEditionId,
      targetEditionId,
      limit: limit,
      offset: offset,
    );
  }
}
