import 'package:dio/dio.dart';
import 'package:flutter_pecha/core/error/exceptions.dart';
import 'package:flutter_pecha/core/utils/app_logger.dart';
import 'package:flutter_pecha/features/library/data/repositories/library_repository.dart';

/// A chant's name and language, as the Chants list shows them.
class ChantName {
  const ChantName({required this.title, required this.language});

  /// In the text's own language, else any it has.
  final String title;
  final String language;
}

/// Names chants from their edition id. Chant books on v2 send only that id
/// (`text_id`), with `title` and `language` null, so the app reads them
/// from the library itself: the edition, then its text, both of which the
/// library repository keeps for the session.
class ChantNames {
  ChantNames(this._library);

  final LibraryRepository _library;
  static final _logger = AppLogger('ChantNames');

  /// The name of [editionId] (an edition id, or a text id from older
  /// books), or null when the library has no such chant (or no name for
  /// it). v2 keeps such chants in the book, where v1 dropped them.
  ///
  /// Any other failure (offline, a server error) is thrown, so a chant is
  /// not called missing because the library could not be reached.
  Future<ChantName?> nameOf(String editionId) async {
    final id = editionId.trim();
    if (id.isEmpty) return null;
    try {
      final edition = await _library.resolveEdition(id);
      final text = await _library.getText(edition.textId);
      final title = text.displayTitle.trim();
      if (title.isEmpty) return null;
      return ChantName(title: title, language: text.language);
    } catch (e) {
      if (!_isNotFound(e)) rethrow;
      _logger.debug('No chant $id in the library: $e');
      return null;
    }
  }

  static bool _isNotFound(Object error) =>
      error is NotFoundException ||
      (error is DioException && error.response?.statusCode == 404);
}
