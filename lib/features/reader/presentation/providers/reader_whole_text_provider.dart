import 'dart:async';
import 'dart:collection';

import 'package:flutter_pecha/core/error/failures.dart';
import 'package:flutter_pecha/core/utils/app_logger.dart';
import 'package:flutter_pecha/features/reader/data/models/navigation_context.dart';
import 'package:flutter_pecha/features/reader/data/models/reader_settings_scope.dart';
import 'package:flutter_pecha/features/reader/domain/layout/reader_layout_context.dart';
import 'package:flutter_pecha/features/reader/presentation/providers/reader_dual_settings_provider.dart';
import 'package:flutter_pecha/features/reader/presentation/providers/reader_settings_providers.dart';
import 'package:flutter_pecha/features/texts/data/models/text/reader_response.dart';
import 'package:flutter_pecha/features/texts/presentation/providers/texts_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:fpdart/fpdart.dart' show Either;

/// A live recitation event's texts are read whole, whether the event is a
/// collection (every text on one page) or a series or plan (a day's texts,
/// one page each): each text, and the one translation shown with it, comes
/// in one request rather than pages of 20, before the page is drawn. Every verse then has its row from the
/// start and keeps it for the whole recitation, so the live verse is found
/// by its id and scrolled to, with no page loading around it to move it.
///
/// Off, every live page reads in pages as before: tests of paged reading
/// turn it off.
bool readerLiveWholeCollection = true;

/// The page size that asks the library for a text's every verse: it serves
/// from the first verse up to this many, in one content request.
const int readerWholeTextSize = 1 << 20;

/// How long a live collection's page waits for every text to come in
/// whole, showing how many have, before it draws the ones in and lets the
/// rest arrive as they come.
const Duration readerLiveCollectionWait = Duration(seconds: 45);

/// The request for [textId]'s every verse: with [versionId], that
/// translation's, paired with [textId]'s verses as the translation layer
/// reads them. [language] is the language a chant was listed in, as the
/// reader sends it.
TextDetailsParams wholeTextParams({
  required String textId,
  String? versionId,
  String? language,
}) => TextDetailsParams(
  textId: textId,
  versionId: versionId,
  direction: 'next',
  language: language,
  size: readerWholeTextSize,
);

/// Whether [response] holds its text's every verse: a library that pages
/// regardless of the size asked for answers with the first page only.
bool isWholeText(ReaderResponse response) =>
    !response.hasNextPage && response.currentSegmentPosition <= 1;

/// Whether a reader opened with [context] on a text with no picked verses
/// ([restricted] false) reads it whole: a live event's text, followed in
/// person, from its collection or from a day of its series or plan.
bool readsWholeText(NavigationContext? context, {required bool restricted}) =>
    readerLiveWholeCollection &&
    !restricted &&
    context != null &&
    (context.source == NavigationSource.groupRecitationCollection ||
        context.source == NavigationSource.plan) &&
    context.isLiveRecitation;

/// The texts of [context]'s day or collection that read whole, as
/// [ReaderWholeTextDownloads.prefetchCollection] takes them: every source
/// of every item, but none restricted to picked verses, each with the
/// language its reader asks in ([ReaderParams.language]).
List<({String textId, String? language})> wholeTextsOf(
  NavigationContext context,
) {
  final texts = <({String textId, String? language})>[];
  final seen = <String>{};
  void add(String textId, List<String>? segmentIds, String? language) {
    if (textId.isEmpty || (segmentIds?.isNotEmpty ?? false)) return;
    if (seen.add(textId)) {
      texts.add((textId: textId, language: language ?? context.language));
    }
  }

  for (final item in context.planTextItems ?? const <PlanTextItem>[]) {
    if (item.sources.isEmpty) {
      add(item.textId, item.segmentIds, null);
    }
    for (final source in item.sources) {
      add(source.textId, source.segmentIds, source.language);
    }
  }
  return texts;
}

/// Fetches whole texts a few at a time, so a collection of thirty does not
/// open thirty downloads at once. A reader on screen goes before texts
/// fetched ahead. Results are [textDetailsFutureProvider]'s, kept for the
/// session, so a text fetched ahead opens from memory.
class ReaderWholeTextDownloads {
  ReaderWholeTextDownloads(this._ref, {this.concurrency = 3});

  final Ref _ref;

  /// Downloads running at once.
  final int concurrency;

  final _logger = AppLogger('WholeTextDownloads');
  final Queue<_Download> _urgent = Queue();
  final Queue<_Download> _ahead = Queue();
  final Map<TextDetailsParams, _Download> _queued = {};
  final Map<TextDetailsParams, Future<ReaderResponse>> _running = {};

  /// Whole texts the readers on screen show, by the id their pages are
  /// fetched under, and how many readers show each: a translation layer of
  /// one of them loads whole too.
  final Map<String, int> _shown = {};

  /// [params]' response; throws when it failed. [urgent] (a reader waiting
  /// for it) puts it before texts fetched ahead, a queued one included.
  Future<ReaderResponse> fetch(TextDetailsParams params, {bool urgent = true}) {
    final cached = cachedWholeText(params);
    if (cached != null) return Future.value(cached);
    final running = _running[params];
    if (running != null) return running;
    final queued = _queued[params];
    if (queued != null) {
      if (urgent && _ahead.remove(queued)) _urgent.add(queued);
      return queued.completer.future;
    }
    final download = _Download(params);
    _queued[params] = download;
    (urgent ? _urgent : _ahead).add(download);
    _pump();
    return download.completer.future;
  }

  /// [params]' response if it is in already, and whole.
  ReaderResponse? cachedWholeText(TextDetailsParams params) {
    final provider = textDetailsFutureProvider(params);
    // Reading one not asked for yet would start its request.
    if (!_ref.exists(provider)) return null;
    final cached = _ref.read(provider).valueOrNull;
    final response = cached?.fold((_) => null, (r) => r);
    return response != null && isWholeText(response) ? response : null;
  }

  void _pump() {
    while (_running.length < concurrency &&
        (_urgent.isNotEmpty || _ahead.isNotEmpty)) {
      final download =
          _urgent.isNotEmpty ? _urgent.removeFirst() : _ahead.removeFirst();
      _queued.remove(download.params);
      final future = _download(download.params);
      _running[download.params] = future;
      future
          .then(
            download.completer.complete,
            onError: (Object e, s) {
              download.completer.completeError(e, s);
            },
          )
          .whenComplete(() {
            _running.remove(download.params);
            _pump();
          });
    }
  }

  Future<ReaderResponse> _download(TextDetailsParams params) async {
    final provider = textDetailsFutureProvider(params);
    final Either<Failure, ReaderResponse> result;
    try {
      result = await _ref.read(provider.future);
    } catch (_) {
      _ref.invalidate(provider);
      rethrow;
    }
    return result.fold((failure) {
      // Kept for the session otherwise: the next ask goes to the network.
      _ref.invalidate(provider);
      throw Exception('Whole text ${params.textId} failed: ${failure.message}');
    }, (response) => response);
  }

  /// A reader shows [textId] whole; [release] when it goes.
  void hold(String textId) =>
      _shown.update(textId, (n) => n + 1, ifAbsent: () => 1);

  void release(String textId) {
    final left = (_shown[textId] ?? 0) - 1;
    if (left <= 0) {
      _shown.remove(textId);
    } else {
      _shown[textId] = left;
    }
  }

  /// Whether a reader on screen shows [textId] whole.
  bool isShownWhole(String textId) => _shown.containsKey(textId);

  /// Fetches ahead, whole, each of [texts] of an event's collection as the
  /// reader will ask for it ([textId] and the language it is listed in),
  /// and the translation it is shown with when one is set already. Opened
  /// before the event's page is entered, the page then opens from memory.
  /// Best effort: a text asked for differently is fetched when opened.
  Future<void> prefetchCollection(
    List<({String textId, String? language})> texts,
  ) async {
    final seen = <String>{};
    for (final text in texts) {
      if (!seen.add('${text.textId} ${text.language}')) continue;
      unawaited(
        _prefetchText(text.textId, text.language).catchError((Object e) {
          _logger.debug('Not fetched ahead: ${text.textId}: $e');
        }),
      );
    }
  }

  Future<void> _prefetchText(String textId, String? language) async {
    final scope = ReaderSettingsScope(
      textId: textId,
      context: ReaderLayoutContext.event,
    );
    final dualNotifier = _ref.read(readerDualSettingsProvider(scope).notifier);
    var dual = _ref.read(readerDualSettingsProvider(scope));
    final listLanguage =
        (language?.trim().isNotEmpty ?? false) ? language!.trim() : null;
    String? primaryId = dual.primary.versionId;
    String? translationId;
    if (primaryId == null) {
      // As the reader opens it: a translation reads as the Translation layer
      // of its root (`ReaderNotifier._openAsTranslation`), unless the layout
      // was picked by hand.
      final settings = _ref.read(readerSettingsRemoteDatasourceProvider);
      final edited =
          dualNotifier.isPrimaryEdited || dualNotifier.isSecondaryEdited;
      if (!edited) {
        try {
          final opened = await settings.fetchVersionInfo(versionId: textId);
          final rootId = opened.parentId;
          if (rootId != null && rootId.isNotEmpty) {
            primaryId = rootId;
            translationId = textId;
          }
        } catch (e) {
          _logger.debug('Original of $textId not resolved ahead: $e');
        }
      }
    }
    if (primaryId == null && listLanguage != null) {
      // The version the reader resolves the listed language to.
      try {
        final versions = await _ref.read(
          readerVersionsProvider(
            ReaderLanguageQuery(textId: textId, language: listLanguage),
          ).future,
        );
        final id = versions.isEmpty ? '' : versions.first.id.trim();
        if (id.isNotEmpty) primaryId = id;
      } catch (_) {}
    }
    primaryId ??= textId;
    dual = _ref.read(readerDualSettingsProvider(scope));
    if (dual.secondaryEnabled && dual.secondary.versionId != null) {
      translationId = dual.secondary.versionId;
    }
    await Future.wait([
      fetch(
        wholeTextParams(textId: primaryId, language: listLanguage),
        urgent: false,
      ),
      if (translationId != null && translationId != primaryId)
        fetch(
          wholeTextParams(textId: primaryId, versionId: translationId),
          urgent: false,
        ),
    ]);
  }
}

class _Download {
  _Download(this.params);

  final TextDetailsParams params;
  final Completer<ReaderResponse> completer = Completer<ReaderResponse>();
}

/// The session's whole-text downloads.
final readerWholeTextDownloadsProvider = Provider<ReaderWholeTextDownloads>(
  ReaderWholeTextDownloads.new,
);
