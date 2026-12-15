import 'dart:convert';

import 'package:flutter_pecha/core/storage/preferences_service.dart';
import 'package:flutter_pecha/core/storage/storage_service.dart';
import 'package:flutter_pecha/core/utils/app_logger.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The verse each text was last read at, so a text opened from the library
/// opens there again, online or not (issue #1376). The most recent [limit]
/// texts are remembered.
class ReadingPlaceStore {
  ReadingPlaceStore({
    StorageService? storage,
    String? Function(String key)? readSync,
    this.limit = 500,
  }) : _storage = storage ?? SharedPreferencesService.instance,
       _readSync =
           readSync ??
           (storage == null
               ? SharedPreferencesService.instance.getSync<String>
               : null);

  static const String storageKey = 'reader_reading_places';

  final StorageService _storage;

  /// Reads preferences already loaded (they are, before the first screen):
  /// a reader opening must not wait on storage to learn where to start.
  final String? Function(String key)? _readSync;
  final int limit;
  final _logger = AppLogger('ReadingPlaceStore');

  /// Text id to verse id, least recently read first.
  Map<String, String>? _places;
  Future<Map<String, String>>? _loading;
  Future<void> _writes = Future.value();

  Future<Map<String, String>> _load() async {
    final loaded = _places;
    if (loaded != null) return loaded;
    return _loading ??= () async {
      String? raw;
      try {
        raw = await _storage.get<String>(storageKey);
      } catch (e) {
        _logger.warning('Reading places unreadable; starting empty', e);
      }
      return _places ??= _decode(raw);
    }();
  }

  Map<String, String> _decode(String? raw) {
    final places = <String, String>{};
    if (raw == null) return places;
    try {
      final json = jsonDecode(raw) as Map<String, dynamic>;
      for (final entry in json.entries) {
        if (entry.value is String) places[entry.key] = entry.value;
      }
    } catch (e) {
      _logger.warning('Reading places unreadable; starting empty', e);
    }
    return places;
  }

  /// The verse [textId] was last read at, without waiting: null when it
  /// was never read, or the preferences are not loaded yet.
  String? placeOf(String textId) => _loadSync()?[textId];

  /// Whether no text has a place yet, without waiting.
  bool get isEmpty => _loadSync()?.isEmpty ?? true;

  Map<String, String>? _loadSync() {
    final loaded = _places;
    if (loaded != null) return loaded;
    final String? raw;
    try {
      raw = _readSync?.call(storageKey);
    } catch (e) {
      return null;
    }
    if (raw == null) return null;
    return _places = _decode(raw);
  }

  /// Records that [textId] is being read at [segmentId].
  Future<void> remember(String textId, String segmentId) async {
    if (textId.isEmpty || segmentId.isEmpty) return;
    final places = await _load();
    if (places[textId] == segmentId) return;
    places
      ..remove(textId)
      ..[textId] = segmentId;
    while (places.length > limit) {
      places.remove(places.keys.first);
    }
    final json = jsonEncode(places);
    _writes = _writes.then((_) async {
      try {
        await _storage.set<String>(storageKey, json);
      } catch (e) {
        _logger.warning('Reading place not saved', e);
      }
    });
    return _writes;
  }
}

final readingPlaceStoreProvider = Provider<ReadingPlaceStore>((ref) {
  return ReadingPlaceStore();
});
