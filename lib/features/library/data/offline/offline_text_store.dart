import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter_pecha/core/utils/app_logger.dart';
import 'package:flutter_pecha/features/library/data/models/library_segment.dart';
import 'package:path_provider/path_provider.dart';

/// One edition kept on the phone whole, as the library sent it: enough for
/// the reader to open it at any verse, page either way, jump by its table
/// of contents and pair it with the translation it was read with, offline.
class OfflineText {
  OfflineText({
    required this.editionId,
    required this.edition,
    required this.text,
    required this.segments,
    required this.contentStart,
    required this.content,
    this.yigchungs = const [],
    this.tableOfContents = const [],
    this.alignments = const {},
  });

  final String editionId;

  /// `GET /v2/editions/{id}`.
  final Map<String, dynamic> edition;

  /// `GET /v2/texts/{id}` of the edition's text.
  final Map<String, dynamic> text;

  /// Every segment of the edition, in reading order.
  final List<Map<String, dynamic>> segments;

  /// The code point [content] starts at: the first verse's span start.
  final int contentStart;

  /// The edition's content from [contentStart] to its last verse's end.
  final String content;

  final List<Map<String, dynamic>> yigchungs;
  final List<Map<String, dynamic>> tableOfContents;

  /// Alignment pairs by `source>target` edition ids; an empty list records
  /// that the library has none that way round.
  final Map<String, List<Map<String, dynamic>>> alignments;

  String get textId => edition['text_id'] as String? ?? '';

  /// Parsed once, for the pages cut from it.
  late final List<LibrarySegment> parsedSegments = segments
      .map(LibrarySegment.fromJson)
      .toList(growable: false);

  late final List<int> _runes = content.runes.toList(growable: false);

  /// The content between code points [spanStart] and [spanEnd], as the
  /// library's content request answers it; null when it reaches outside
  /// what is kept.
  String? contentBetween(int spanStart, int spanEnd) {
    final start = spanStart - contentStart;
    final end = spanEnd - contentStart;
    if (start < 0 || end > _runes.length || start > end) return null;
    return String.fromCharCodes(_runes, start, end);
  }

  OfflineText withAlignments(
    Map<String, List<Map<String, dynamic>>> alignments,
  ) => OfflineText(
    editionId: editionId,
    edition: edition,
    text: text,
    segments: segments,
    contentStart: contentStart,
    content: content,
    yigchungs: yigchungs,
    tableOfContents: tableOfContents,
    alignments: alignments,
  );

  static const int formatVersion = 1;

  Map<String, dynamic> toJson() => {
    'format': formatVersion,
    'edition_id': editionId,
    'edition': edition,
    'text': text,
    'segments': segments,
    'content_start': contentStart,
    'content': content,
    'yigchungs': yigchungs,
    'table_of_contents': tableOfContents,
    'alignments': alignments,
  };

  /// Null for a file written in another format.
  static OfflineText? fromJson(Map<String, dynamic> json) {
    if (json['format'] != formatVersion) return null;
    List<Map<String, dynamic>> maps(Object? list) =>
        (list as List? ?? const []).cast<Map<String, dynamic>>();
    return OfflineText(
      editionId: json['edition_id'] as String,
      edition: json['edition'] as Map<String, dynamic>,
      text: json['text'] as Map<String, dynamic>,
      segments: maps(json['segments']),
      contentStart: json['content_start'] as int,
      content: json['content'] as String,
      yigchungs: maps(json['yigchungs']),
      tableOfContents: maps(json['table_of_contents']),
      alignments: {
        for (final entry
            in (json['alignments'] as Map<String, dynamic>? ?? const {})
                .entries)
          entry.key: maps(entry.value),
      },
    );
  }
}

/// What the store knows of a kept edition without opening its file.
class OfflineTextEntry {
  const OfflineTextEntry({
    required this.editionId,
    required this.textId,
    required this.bytes,
    required this.lastOpened,
    required this.lastChecked,
  });

  final String editionId;
  final String textId;

  /// Size of the file on the phone.
  final int bytes;

  /// When a reader last opened it: the oldest is removed first.
  final DateTime lastOpened;

  /// When it was last fetched from the library and compared.
  final DateTime lastChecked;

  OfflineTextEntry copyWith({
    int? bytes,
    DateTime? lastOpened,
    DateTime? lastChecked,
  }) => OfflineTextEntry(
    editionId: editionId,
    textId: textId,
    bytes: bytes ?? this.bytes,
    lastOpened: lastOpened ?? this.lastOpened,
    lastChecked: lastChecked ?? this.lastChecked,
  );

  Map<String, dynamic> toJson() => {
    'edition_id': editionId,
    'text_id': textId,
    'bytes': bytes,
    'last_opened': lastOpened.millisecondsSinceEpoch,
    'last_checked': lastChecked.millisecondsSinceEpoch,
  };

  static OfflineTextEntry fromJson(Map<String, dynamic> json) =>
      OfflineTextEntry(
        editionId: json['edition_id'] as String,
        textId: json['text_id'] as String? ?? '',
        bytes: json['bytes'] as int? ?? 0,
        lastOpened: DateTime.fromMillisecondsSinceEpoch(
          json['last_opened'] as int? ?? 0,
        ),
        lastChecked: DateTime.fromMillisecondsSinceEpoch(
          json['last_checked'] as int? ?? 0,
        ),
      );
}

/// How [OfflineTextStore.write] went.
enum OfflineWrite {
  /// Kept for the first time.
  added,

  /// The library sent what was kept already; only checked again.
  unchanged,

  /// A newer version replaced the one kept.
  replaced,

  /// Not kept: larger than one text may be, or the file could not be written.
  skipped,
}

/// Texts opened in the reader, kept whole on the phone: one gzip file per
/// edition and a small index. Files live in app support storage, so the
/// system does not clear them as it may a cache, and the store removes the
/// least recently opened once they pass [maxBytes]. The editions on screen
/// ([hold]) are never removed.
class OfflineTextStore {
  OfflineTextStore({
    Future<Directory> Function()? directory,
    this.maxBytes = 100 * 1024 * 1024,
    this.maxTextBytes = 20 * 1024 * 1024,
    this.memoryCapacity = 6,
    this.maxIdle = const Duration(days: 14),
    DateTime Function()? clock,
  }) : _directory = directory ?? _defaultDirectory,
       _clock = clock ?? DateTime.now;

  /// Every kept file together stays under this.
  final int maxBytes;

  /// A text whose file is larger than this is not kept.
  final int maxTextBytes;

  /// Opened files held decoded, as the reader's editions are in memory.
  final int memoryCapacity;

  /// A kept text not opened for this long is removed, at startup and
  /// whenever a text is kept: the phone holds what is being read, not
  /// everything ever opened.
  final Duration maxIdle;

  final Future<Directory> Function() _directory;
  final DateTime Function() _clock;
  final _logger = AppLogger('OfflineTextStore');

  static Future<Directory> _defaultDirectory() async {
    final support = await getApplicationSupportDirectory();
    return Directory('${support.path}/offline_texts');
  }

  Future<void>? _ready;
  Directory? _root;
  final Map<String, OfflineTextEntry> _entries = {};

  /// Least recently used first.
  final Map<String, OfflineText> _memory = {};
  final Map<String, Future<OfflineText?>> _reading = {};
  final Map<String, int> _held = {};

  /// Loads the index. Called at startup so the first reader finds it;
  /// every other call waits for it too.
  Future<void> init() => _ready ??= _load();

  Future<void> _load() async {
    try {
      final root = await _directory();
      await root.create(recursive: true);
      _root = root;
      final index = File('${root.path}/index.json');
      if (await index.exists()) {
        final json = jsonDecode(await index.readAsString()) as List;
        for (final item in json.cast<Map<String, dynamic>>()) {
          final entry = OfflineTextEntry.fromJson(item);
          if (await _file(entry.editionId).exists()) {
            _entries[entry.editionId] = entry;
          }
        }
      }
      await _removeIdle();
    } catch (e, st) {
      // A broken index loses the list, not the app: texts are kept again
      // as they are opened.
      _logger.warning('Offline texts index unreadable; starting empty', e, st);
      _entries.clear();
    }
  }

  File _file(String editionId) =>
      File('${_root!.path}/${Uri.encodeComponent(editionId)}.json.gz');

  /// False where the phone's storage could not be opened (tests, a full
  /// disk at startup): nothing is kept and the network is used as before.
  bool get isAvailable => _root != null;

  OfflineTextEntry? entry(String editionId) => _entries[editionId];

  Iterable<OfflineTextEntry> get entries => _entries.values;

  int get totalBytes => _entries.values.fold(0, (sum, e) => sum + e.bytes);

  /// A kept edition of [textId], the most recently opened when several.
  String? editionOfText(String textId) {
    OfflineTextEntry? best;
    for (final entry in _entries.values) {
      if (entry.textId != textId) continue;
      if (best == null || entry.lastOpened.isAfter(best.lastOpened)) {
        best = entry;
      }
    }
    return best?.editionId;
  }

  /// [editionId] as kept, or null when it is not (or its file is broken,
  /// which is then dropped).
  Future<OfflineText?> read(String editionId) async {
    await init();
    if (!_entries.containsKey(editionId)) return null;
    final hit = _memory.remove(editionId);
    if (hit != null) return _memory[editionId] = hit;
    // A block body: [Map.remove] would hand back this very future, which
    // `whenComplete` would then wait on forever.
    return _reading[editionId] ??= _readFile(editionId).whenComplete(() {
      _reading.remove(editionId);
    });
  }

  Future<OfflineText?> _readFile(String editionId) async {
    try {
      // A whole text can be megabytes: unzipping and parsing it on the UI
      // isolate would freeze the reader while it opens.
      final json = await Isolate.run(_DecodeJob(_file(editionId).path).call);
      final text = OfflineText.fromJson(json);
      if (text == null) {
        await remove(editionId);
        return null;
      }
      _remember(text);
      return text;
    } catch (e, st) {
      _logger.warning('Kept text $editionId unreadable; dropped', e, st);
      await remove(editionId);
      return null;
    }
  }

  void _remember(OfflineText text) {
    _memory
      ..remove(text.editionId)
      ..[text.editionId] = text;
    while (_memory.length > memoryCapacity) {
      _memory.remove(_memory.keys.first);
    }
  }

  /// Keeps [text], replacing the version kept before. The file is written
  /// beside the old one and renamed over it, so a crash never leaves half a
  /// text. Then the least recently opened texts go until the rest fit.
  Future<OfflineWrite> write(OfflineText text) async {
    await init();
    if (_root == null) return OfflineWrite.skipped;
    final now = _clock();
    final id = text.editionId;
    final previous = _entries[id];
    try {
      final file = _file(id);
      // Encoding, comparing with the kept copy and zipping run off the UI
      // isolate: the reader is on screen while a text is kept.
      final bytes = await Isolate.run(
        _EncodeJob(text.toJson(), previous == null ? null : file.path).call,
      );
      if (bytes == null) {
        _entries[id] = previous!.copyWith(lastOpened: now, lastChecked: now);
        _remember(text);
        await _evict(keep: id);
        await _saveIndex();
        return OfflineWrite.unchanged;
      }
      if (bytes.length > maxTextBytes || bytes.length > maxBytes) {
        _logger.info('$id is ${bytes.length} bytes; not kept');
        return OfflineWrite.skipped;
      }
      final temporary = File('${file.path}.tmp');
      await temporary.writeAsBytes(bytes, flush: true);
      await temporary.rename(file.path);
      _entries[id] = OfflineTextEntry(
        editionId: id,
        textId: text.textId,
        bytes: bytes.length,
        lastOpened: now,
        lastChecked: now,
      );
      _remember(text);
      await _removeIdle();
      await _evict(keep: id);
      await _saveIndex();
      return previous == null ? OfflineWrite.added : OfflineWrite.replaced;
    } catch (e, st) {
      _logger.warning('Could not keep $id', e, st);
      return OfflineWrite.skipped;
    }
  }

  /// Records that a reader opened [editionId], so it is removed last.
  Future<void> markOpened(String editionId) async {
    await init();
    final entry = _entries[editionId];
    if (entry == null) return;
    _entries[editionId] = entry.copyWith(lastOpened: _clock());
    await _saveIndex();
  }

  Future<void> remove(String editionId) async {
    await init();
    await _delete(editionId);
  }

  /// [remove] without waiting for [init]: for use while it runs.
  Future<void> _delete(String editionId) async {
    _memory.remove(editionId);
    if (_entries.remove(editionId) == null || _root == null) return;
    try {
      final file = _file(editionId);
      if (await file.exists()) await file.delete();
    } catch (e) {
      _logger.warning('Could not delete kept text $editionId', e);
    }
    await _saveIndex();
  }

  /// A reader shows [editionId]; it is not removed until [release].
  void hold(String editionId) =>
      _held.update(editionId, (n) => n + 1, ifAbsent: () => 1);

  void release(String editionId) {
    final left = (_held[editionId] ?? 0) - 1;
    if (left <= 0) {
      _held.remove(editionId);
      // Texts kept while others were held can leave the store over its
      // cap; the released one may now be removed.
      if (_root != null && totalBytes > maxBytes) {
        _trim = _evict(keep: null)
            .then((_) => _saveIndex())
            .catchError(
              (Object e) => _logger.warning('Could not trim kept texts', e),
            );
        unawaited(_trim);
      }
    } else {
      _held[editionId] = left;
    }
  }

  Future<void> _trim = Future.value();

  /// Completes when the trim the last [release] started in the background
  /// has removed its texts and saved the index.
  @visibleForTesting
  Future<void> get trimmed => _trim;

  Future<void> _evict({required String? keep}) async {
    if (totalBytes <= maxBytes) return;
    final candidates =
        _entries.values
            .where(
              (e) => e.editionId != keep && !_held.containsKey(e.editionId),
            )
            .toList()
          ..sort((a, b) => a.lastOpened.compareTo(b.lastOpened));
    for (final entry in candidates) {
      if (totalBytes <= maxBytes) break;
      _logger.info('Removing ${entry.editionId}, least recently opened');
      await _delete(entry.editionId);
    }
  }

  /// Removes the texts not opened for [maxIdle], except those on screen.
  Future<void> _removeIdle() async {
    final cutoff = _clock().subtract(maxIdle);
    final idle =
        _entries.values
            .where(
              (e) =>
                  e.lastOpened.isBefore(cutoff) &&
                  !_held.containsKey(e.editionId),
            )
            .map((e) => e.editionId)
            .toList();
    for (final editionId in idle) {
      _logger.info(
        'Removing $editionId, not opened for ${maxIdle.inDays} days',
      );
      await _delete(editionId);
    }
  }

  Future<void> _indexWrites = Future.value();

  /// One index write at a time: they share a temporary file.
  Future<void> _saveIndex() =>
      _indexWrites = _indexWrites.then((_) => _writeIndex());

  Future<void> _writeIndex() async {
    final root = _root;
    if (root == null) return;
    try {
      final index = File('${root.path}/index.json');
      final temporary = File('${index.path}.tmp');
      await temporary.writeAsString(
        jsonEncode([for (final e in _entries.values) e.toJson()]),
        flush: true,
      );
      await temporary.rename(index.path);
    } catch (e, st) {
      _logger.warning('Could not save the offline texts index', e, st);
    }
  }
}

/// Reads and parses a kept file, in its own isolate.
class _DecodeJob {
  const _DecodeJob(this.path);

  final String path;

  Map<String, dynamic> call() =>
      jsonDecode(utf8.decode(gzip.decode(File(path).readAsBytesSync())))
          as Map<String, dynamic>;
}

/// Encodes and zips a text, in its own isolate. Null when [keptPath] holds
/// the same text already, so an unchanged text is not written again.
class _EncodeJob {
  const _EncodeJob(this.json, this.keptPath);

  final Map<String, dynamic> json;
  final String? keptPath;

  Uint8List? call() {
    final encoded = jsonEncode(json);
    final kept = keptPath;
    if (kept != null) {
      try {
        final previous = utf8.decode(gzip.decode(File(kept).readAsBytesSync()));
        if (previous == encoded) return null;
      } catch (_) {
        // An unreadable kept copy is simply replaced.
      }
    }
    return Uint8List.fromList(gzip.encode(utf8.encode(encoded)));
  }
}
