import 'package:flutter_pecha/shared/utils/helper_functions.dart';

/// A verse's lines as the page lays them out: the original as one block,
/// then the translation as another, each keeping its own line breaks. Lines
/// are never interleaved, even when both have as many lines (#1356).
class ReaderVerseLines {
  const ReaderVerseLines({required this.original, required this.translation});

  /// The whole original as one entry; empty when the original is not shown.
  final List<String> original;

  /// The translation's, the same way.
  final List<String> translation;
}

final _lineBreak = RegExp(r'<br\s*/?>', caseSensitive: false);
final _tags = RegExp(r'<[^>]*>');

/// [html] split at its soft breaks (`⤵`, or `<br>` once normalised), blank
/// lines dropped.
List<String> splitVerseLines(String? html) => [
  for (final line in normalizeSegmentHtml(html).split(_lineBreak))
    if (line.replaceAll(_tags, '').replaceAll('&nbsp;', ' ').trim().isNotEmpty)
      line.trim(),
];

/// Lays [original] and [translation] (either may be null when not shown)
/// out as two blocks, original first, blank lines dropped.
ReaderVerseLines verseBlocks(String? original, String? translation) {
  final o = original == null ? const <String>[] : splitVerseLines(original);
  final t =
      translation == null ? const <String>[] : splitVerseLines(translation);
  return ReaderVerseLines(
    original: [if (o.isNotEmpty) o.join('<br>')],
    translation: [if (t.isNotEmpty) t.join('<br>')],
  );
}
