import 'package:flutter_pecha/core/cache/screen_cache/screen_cache_providers.dart';
import 'package:flutter_pecha/core/di/core_providers.dart';
import 'package:flutter_pecha/features/library/data/datasource/library_remote_datasource.dart';
import 'package:flutter_pecha/features/library/data/models/library_recording.dart';
import 'package:flutter_pecha/features/library/data/offline/offline_library_datasource.dart';
import 'package:flutter_pecha/features/library/data/offline/offline_text_saver.dart';
import 'package:flutter_pecha/features/library/data/offline/offline_text_store.dart';
import 'package:flutter_pecha/features/library/data/repositories/library_repository.dart';
import 'package:flutter_pecha/features/texts/data/repositories/texts_repository.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

final libraryRemoteDatasourceProvider = Provider<LibraryRemoteDatasource>((
  ref,
) {
  return LibraryRemoteDatasource(dio: ref.watch(libraryDioProvider));
});

/// Texts opened in the reader, kept whole on the phone (issue #1376).
final offlineTextStoreProvider = Provider<OfflineTextStore>((ref) {
  return OfflineTextStore();
});

/// Keeps each text the reader opens on the phone, in the background.
final offlineTextSaverProvider = Provider<OfflineTextSaver>((ref) {
  return OfflineTextSaver(
    remote: ref.watch(libraryRemoteDatasourceProvider),
    store: ref.watch(offlineTextStoreProvider),
    // Pages saved from the version just replaced would mix old and new.
    onReplaced: (editionId) => ref
        .read(screenCacheStoreProvider)
        .removeWhere((key) => TextsRepository.isPageOf(key, editionId)),
  );
});

/// One instance per app so text, edition and segment lookups stay memoized.
/// Kept texts are read from the phone; the rest from the network.
final libraryRepositoryProvider = Provider<LibraryRepository>((ref) {
  return LibraryRepository(
    datasource: OfflineLibraryDatasource(
      dio: ref.watch(libraryDioProvider),
      store: ref.watch(offlineTextStoreProvider),
    ),
  );
});

/// Recordings of one chant (edition id), those that follow it first.
/// Memoized by the repository; dropped here once nothing listens.
final chantRecordingsProvider = FutureProvider.autoDispose
    .family<List<LibraryRecording>, String>((ref, editionId) {
      return ref.watch(libraryRepositoryProvider).getChantRecordings(editionId);
    });
