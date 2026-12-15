import 'package:flutter/material.dart';
import 'package:flutter_pecha/features/reader/data/models/reader_state.dart';
import 'package:flutter_pecha/features/reader/presentation/providers/reader_notifier.dart';
import 'package:flutter_pecha/features/reader/presentation/utils/reader_analytics.dart';
import 'package:flutter_pecha/features/reader/presentation/widgets/reader_commentary/commentary_list_order.dart';
import 'package:flutter_pecha/features/reader/presentation/widgets/reader_commentary/commentary_skeleton.dart';
import 'package:flutter_pecha/features/reader/presentation/widgets/reader_panels/reader_panel_error.dart';
import 'package:flutter_pecha/features/reader/presentation/widgets/reader_panels/reader_resource_list.dart';
import 'package:flutter_pecha/features/texts/data/models/commentary/segment_commentary.dart';
import 'package:flutter_pecha/features/texts/presentation/providers/segment_provider.dart';
import 'package:flutter_pecha/shared/utils/helper_functions.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The verse sheet's Commentary tab: the verse's commentaries.
class ReaderCommentaryPanel extends ConsumerWidget {
  final String segmentId;
  final String textLanguage;
  final ReaderParams params;

  const ReaderCommentaryPanel({
    super.key,
    required this.segmentId,
    required this.textLanguage,
    required this.params,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final segmentCommentaries = ref.watch(
      segmentCommentaryFutureProvider(segmentId),
    );

    return segmentCommentaries.when(
      data:
          (data) => _CommentaryList(
            commentaries: data.commentaries,
            textLanguage: textLanguage,
            commentaryTextId:
                params.navigationContext?.currentItem?.commentaryTextId,
            onOpened:
                (entry) => ref
                    .read(readerAnalyticsProvider)
                    .resourceOpened(
                      textId: params.textId,
                      segmentId: segmentId,
                      tab: ReaderResourceTab.commentary,
                      resourceId: entry.resourceId,
                      resourceLanguage: entry.language,
                    ),
          ),
      error:
          (error, _) => ReaderPanelError(
            error: error,
            onRetry:
                () => ref.invalidate(
                  segmentCommentaryFutureProvider(segmentId),
                ),
          ),
      loading: () => const CommentarySkeleton(),
    );
  }
}

class _CommentaryList extends StatelessWidget {
  const _CommentaryList({
    required this.commentaries,
    required this.textLanguage,
    required this.commentaryTextId,
    required this.onOpened,
  });

  final List<SegmentCommentary> commentaries;
  final String textLanguage;
  final String? commentaryTextId;
  final ValueChanged<ReaderResourceEntry> onOpened;

  @override
  Widget build(BuildContext context) {
    final order = orderCommentaries(
      commentaries: commentaries,
      textLanguage: textLanguage,
      commentaryTextId: commentaryTextId,
    );
    final pinned = order.pinned;
    return ReaderResourceList(
      textLanguage: textLanguage,
      firstLanguage: pinned?.language,
      rememberAs: 'commentary',
      onOpened: onOpened,
      entries: [
        if (pinned != null) _entry(pinned),
        for (final code in order.languageCodes)
          for (final commentary
              in order.byLanguage[code] ?? const <SegmentCommentary>[])
            _entry(commentary),
      ],
    );
  }

  static ReaderResourceEntry _entry(SegmentCommentary commentary) =>
      ReaderResourceEntry(
        resourceId: commentary.textId,
        content: commentary.segments
            .map((s) => normalizeSegmentHtml(s.content))
            .where((s) => s.isNotEmpty)
            .join('<br><br>'),
        language: commentary.language,
        title: commentary.title,
        source: commentary.source,
        license: commentary.license,
      );
}
