import 'package:dio/dio.dart';
import 'package:flutter_pecha/features/library/data/models/library_alignment.dart';
import 'package:flutter_pecha/features/library/data/models/library_edition.dart';
import 'package:flutter_pecha/features/library/data/models/library_language.dart';
import 'package:flutter_pecha/features/library/data/models/library_license.dart';
import 'package:flutter_pecha/features/library/data/models/library_recording.dart';
import 'package:flutter_pecha/features/library/data/models/library_search_result.dart';
import 'package:flutter_pecha/features/library/data/models/library_segment.dart';
import 'package:flutter_pecha/features/library/data/models/library_text.dart';
import 'package:flutter_pecha/features/library/data/models/library_toc.dart';
import 'package:flutter_pecha/features/library/data/models/library_yigchung.dart';

/// Library (texts) API. Errors are mapped by ErrorInterceptor and propagate.
class LibraryRemoteDatasource {
  LibraryRemoteDatasource({required this.dio});

  final Dio dio;

  /// [tagGroups] are sent as repeated `tag_id` keys: a text must match every
  /// group (AND) and at least one of the comma-separated ids inside a group
  /// (OR), so `['A,B', 'C']` is `(A OR B) AND C`. Ids must be non-empty, or
  /// the library answers 422.
  ///
  /// [title] filters by title and must be at least two characters.
  ///
  /// Only [LibraryLicense.allowed] texts are listed: copyrighted ones are not.
  Future<LibraryTextPage> fetchTexts({
    required List<String> tagGroups,
    String? language,
    String? title,
    int limit = 20,
    int offset = 0,
    bool noCache = false,
  }) async {
    final response = await dio.get(
      '/v2/texts',
      queryParameters: {
        if (language != null && language.isNotEmpty) 'language': language,
        if (title != null && title.isNotEmpty) 'title': title,
        'tag_id': tagGroups,
        'license': LibraryLicense.allowed,
        'limit': limit,
        'offset': offset,
      },
      // Repeated `tag_id=` and `license=` keys, not one comma-joined value.
      options: Options(
        listFormat: ListFormat.multi,
        extra: {if (noCache) 'no_cache': true},
      ),
    );
    return LibraryTextPage.fromJson(_asMap(response.data, '/v2/texts'));
  }

  Future<LibraryText> fetchText(String textId) async =>
      LibraryText.fromJson(await fetchTextJson(textId));

  /// [fetchText] as the library sends it, for keeping a text on the phone.
  Future<Map<String, dynamic>> fetchTextJson(String textId) async {
    final response = await dio.get('/v2/texts/$textId');
    return _asMap(response.data, '/v2/texts/{id}');
  }

  Future<LibraryEdition> fetchEdition(String editionId) async =>
      LibraryEdition.fromJson(await fetchEditionJson(editionId));

  /// [fetchEdition] as the library sends it.
  Future<Map<String, dynamic>> fetchEditionJson(String editionId) async {
    final response = await dio.get('/v2/editions/$editionId');
    return _asMap(response.data, '/v2/editions/{id}');
  }

  /// The stored transliterations that render [editionId], with their
  /// script, audience and staleness.
  Future<List<LibraryEdition>> fetchTransliterations(String editionId) async {
    final response = await dio.get('/v2/editions/$editionId/transliterations');
    return _asList(
      response.data,
      '/v2/editions/{id}/transliterations',
    ).map(LibraryEdition.fromJson).toList(growable: false);
  }

  Future<LibrarySegmentPage> fetchEditionSegments(
    String editionId, {
    int limit = 500,
    int offset = 0,
  }) async => LibrarySegmentPage.fromJson(
    await fetchEditionSegmentsJson(editionId, limit: limit, offset: offset),
  );

  /// [fetchEditionSegments] as the library sends it.
  Future<Map<String, dynamic>> fetchEditionSegmentsJson(
    String editionId, {
    int limit = 500,
    int offset = 0,
  }) async {
    final response = await dio.get(
      '/v2/editions/$editionId/segmentation/segments',
      queryParameters: {'limit': limit, 'offset': offset},
    );
    return _asMap(response.data, '/v2/editions/{id}/segmentation/segments');
  }

  Future<String> fetchEditionContent(
    String editionId, {
    required int spanStart,
    required int spanEnd,
  }) async {
    final response = await dio.get(
      '/v2/editions/$editionId/content',
      queryParameters: {'span_start': spanStart, 'span_end': spanEnd},
    );
    return _asContent(response.data, '/v2/editions/{id}/content');
  }

  Future<LibraryAlignmentPage> fetchAlignments(
    String sourceEditionId,
    String targetEditionId, {
    int limit = 500,
    int offset = 0,
  }) async => LibraryAlignmentPage.fromJson(
    await fetchAlignmentsJson(
      sourceEditionId,
      targetEditionId,
      limit: limit,
      offset: offset,
    ),
  );

  /// [fetchAlignments] as the library sends it.
  Future<Map<String, dynamic>> fetchAlignmentsJson(
    String sourceEditionId,
    String targetEditionId, {
    int limit = 500,
    int offset = 0,
  }) async {
    final response = await dio.get(
      '/v2/editions/$sourceEditionId/alignments/$targetEditionId',
      queryParameters: {'limit': limit, 'offset': offset},
    );
    return _asMap(response.data, '/v2/editions/{id}/alignments/{id}');
  }

  Future<List<LibraryTableOfContents>> fetchTableOfContents(
    String editionId,
  ) async => (await fetchTableOfContentsJson(
    editionId,
  )).map(LibraryTableOfContents.fromJson).toList(growable: false);

  /// [fetchTableOfContents] as the library sends it.
  Future<List<Map<String, dynamic>>> fetchTableOfContentsJson(
    String editionId,
  ) async {
    final response = await dio.get('/v2/editions/$editionId/table-of-contents');
    return _asList(
      response.data,
      '/v2/editions/{id}/table-of-contents',
    ).toList(growable: false);
  }

  Future<List<LibraryYigchung>> fetchYigchungs(String editionId) async =>
      (await fetchYigchungsJson(
        editionId,
      )).map(LibraryYigchung.fromJson).toList(growable: false);

  /// [fetchYigchungs] as the library sends it.
  Future<List<Map<String, dynamic>>> fetchYigchungsJson(
    String editionId,
  ) async {
    final response = await dio.get('/v2/editions/$editionId/yigchungs');
    return _asList(
      response.data,
      '/v2/editions/{id}/yigchungs',
    ).toList(growable: false);
  }

  Future<LibrarySegment> fetchSegment(String segmentId) async {
    final response = await dio.get('/v2/segments/$segmentId');
    return LibrarySegment.fromJson(_asMap(response.data, '/v2/segments/{id}'));
  }

  Future<LibrarySegmentPage> fetchRelatedSegments(
    String segmentId, {
    int limit = 20,
    int offset = 0,
  }) async {
    final response = await dio.get(
      '/v2/segments/$segmentId/related',
      queryParameters: {
        'license': LibraryLicense.allowed,
        'limit': limit,
        'offset': offset,
      },
      // Repeated `license=` keys; the library filters before paging.
      options: Options(listFormat: ListFormat.multi),
    );
    return LibrarySegmentPage.fromJson(
      _asMap(response.data, '/v2/segments/{id}/related'),
    );
  }

  Future<String> fetchSegmentContent(String segmentId) async {
    final response = await dio.get('/v2/segments/$segmentId/content');
    return _asContent(response.data, '/v2/segments/{id}/content');
  }

  Future<List<LibraryLanguage>> fetchLanguages() async {
    final response = await dio.get('/v2/languages');
    return _asList(
      response.data,
      '/v2/languages',
    ).map(LibraryLanguage.fromJson).toList(growable: false);
  }

  /// Recordings that follow [editionId]; only these can highlight its verses.
  Future<List<LibraryRecording>> fetchEditionRecordings(
    String editionId,
  ) async {
    final response = await dio.get('/v2/editions/$editionId/recordings');
    return _asList(
      response.data,
      '/v2/editions/{id}/recordings',
    ).map(LibraryRecording.fromJson).toList(growable: false);
  }

  /// Every performance of [textId], including ones not linked to an edition.
  Future<List<LibraryAudio>> fetchTextAudios(String textId) async {
    final response = await dio.get('/v2/texts/$textId/audios');
    return _asList(
      response.data,
      '/v2/texts/{id}/audios',
    ).map(LibraryAudio.fromJson).toList(growable: false);
  }

  /// One performance's files.
  Future<List<LibraryRecording>> fetchAudioRecordings(String audioId) async {
    final response = await dio.get('/v2/audios/$audioId/recordings');
    return _asList(
      response.data,
      '/v2/audios/{id}/recordings',
    ).map(LibraryRecording.fromJson).toList(growable: false);
  }

  /// A presigned link to [recordingId]'s file. Never cached: it expires.
  Future<LibraryAudioUrl> fetchRecordingAudioUrl(String recordingId) async {
    final response = await dio.get(
      '/v2/recordings/$recordingId/audio-url',
      options: Options(extra: {'no_cache': true}),
    );
    return LibraryAudioUrl.fromJson(
      _asMap(response.data, '/v2/recordings/{id}/audio-url'),
    );
  }

  Future<List<LibrarySearchResult>> searchContent({
    required String query,
    String? textId,
    String? editionId,
    int limit = 50,
    String searchType = 'exact',
  }) async {
    final response = await dio.get(
      '/v2/content-search',
      queryParameters: {
        'query': query,
        'search_type': searchType,
        'limit': limit,
        if (textId != null) 'text_id': textId,
        if (editionId != null) 'edition_id': editionId,
      },
    );
    return _asList(
      response.data,
      '/v2/content-search',
    ).map(LibrarySearchResult.fromJson).toList(growable: false);
  }

  static Map<String, dynamic> _asMap(Object? data, String endpoint) {
    if (data is Map<String, dynamic>) return data;
    throw FormatException('Unexpected $endpoint payload type');
  }

  static Iterable<Map<String, dynamic>> _asList(Object? data, String endpoint) {
    if (data is List) return data.whereType<Map<String, dynamic>>();
    throw FormatException('Unexpected $endpoint payload type');
  }

  // Content endpoints return a bare JSON string.
  static String _asContent(Object? data, String endpoint) {
    if (data is String) return data;
    if (data is Map<String, dynamic> && data['content'] is String) {
      return data['content'] as String;
    }
    throw FormatException('Unexpected $endpoint payload type');
  }
}
