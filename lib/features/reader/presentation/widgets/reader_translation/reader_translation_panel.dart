import 'package:flutter/material.dart';
import 'package:flutter_pecha/core/extensions/context_ext.dart';
import 'package:flutter_pecha/features/reader/data/models/reader_state.dart';
import 'package:flutter_pecha/features/reader/presentation/providers/reader_notifier.dart';
import 'package:flutter_pecha/features/reader/presentation/utils/reader_analytics.dart';
import 'package:flutter_pecha/features/reader/presentation/utils/reader_shown_translation.dart';
import 'package:flutter_pecha/features/reader/presentation/widgets/reader_commentary/commentary_skeleton.dart';
import 'package:flutter_pecha/features/reader/presentation/widgets/reader_panels/reader_panel_constants.dart';
import 'package:flutter_pecha/features/reader/presentation/widgets/reader_panels/reader_panel_error.dart';
import 'package:flutter_pecha/features/reader/presentation/widgets/reader_panels/reader_resource_list.dart';
import 'package:flutter_pecha/features/reader/presentation/widgets/reader_translation/translation_list_order.dart';
import 'package:flutter_pecha/features/texts/data/models/translation/segment_translation.dart';
import 'package:flutter_pecha/features/texts/presentation/providers/segment_provider.dart';
import 'package:flutter_pecha/shared/utils/helper_functions.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The verse sheet's Versions tab, or with [rootText] its Root text tab.
class ReaderTranslationPanel extends ConsumerWidget {
  final String segmentId;

  /// The verse's number, which the translation layer's lines are keyed by.
  final int segmentNumber;
  final String textLanguage;
  final ReaderParams params;

  /// Shows the root work of a commentary instead of the versions.
  final bool rootText;

  const ReaderTranslationPanel({
    super.key,
    required this.segmentId,
    required this.segmentNumber,
    required this.textLanguage,
    required this.params,
    this.rootText = false,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final provider =
        rootText
            ? segmentRootTextsFutureProvider(segmentId)
            : segmentTranslationsFutureProvider(segmentId);
    final segmentTranslations = ref.watch(provider);
    final hiddenEditionId = readerShownTranslationId(
      ref,
      params: params,
      segmentNumber: segmentNumber,
      watch: true,
    );

    return segmentTranslations.when(
      data:
          (data) => _TranslationList(
            translations: data.translations,
            textLanguage: textLanguage,
            rootText: rootText,
            hiddenEditionId: hiddenEditionId,
            translationTextId:
                rootText
                    ? null
                    : params.navigationContext?.currentItem?.translationTextId,
            onOpened:
                (entry) => ref
                    .read(readerAnalyticsProvider)
                    .resourceOpened(
                      textId: params.textId,
                      segmentId: segmentId,
                      tab:
                          rootText
                              ? ReaderResourceTab.rootText
                              : ReaderResourceTab.versions,
                      resourceId: entry.resourceId,
                      resourceLanguage: entry.language,
                    ),
          ),
      error:
          (error, _) => ReaderPanelError(
            error: error,
            onRetry: () => ref.invalidate(provider),
          ),
      loading: () => const CommentarySkeleton(),
    );
  }
}

class _TranslationList extends StatelessWidget {
  const _TranslationList({
    required this.translations,
    required this.textLanguage,
    required this.rootText,
    required this.translationTextId,
    required this.hiddenEditionId,
    required this.onOpened,
  });

  final List<SegmentTranslation> translations;
  final String textLanguage;
  final bool rootText;
  final String? translationTextId;
  final String? hiddenEditionId;
  final ValueChanged<ReaderResourceEntry> onOpened;

  @override
  Widget build(BuildContext context) {
    final order = orderTranslations(
      translations: translations,
      textLanguage: textLanguage,
      translationTextId: translationTextId,
      hiddenEditionId: hiddenEditionId,
    );
    if (order.isEmpty) {
      return const _EmptyState();
    }
    final pinned = order.pinned;
    return ReaderResourceList(
      textLanguage: textLanguage,
      firstLanguage: pinned?.language,
      rememberAs: rootText ? 'root' : 'versions',
      onOpened: onOpened,
      entries: [
        if (pinned != null) _entry(pinned),
        for (final group in order.groups)
          for (final translation in group.value) _entry(translation),
      ],
    );
  }

  static ReaderResourceEntry _entry(SegmentTranslation translation) =>
      ReaderResourceEntry(
        id: translation.editionId,
        resourceId: translation.editionId ?? translation.textId,
        content: translation.segments
            .map((s) => normalizeSegmentHtml(s.content))
            .where((s) => s.isNotEmpty)
            .join('<br><br>'),
        language: translation.language,
        title: translation.title,
        source: translation.source,
        license: translation.license,
      );
}

class _EmptyState extends StatelessWidget {
  const _EmptyState();

  @override
  Widget build(BuildContext context) {
    final localizations = context.l10n;
    final theme = Theme.of(context);
    return SingleChildScrollView(
      child: Padding(
        padding: const EdgeInsets.all(
          ReaderPanelConstants.horizontalPadding * 2,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.translate_outlined,
              size: 48,
              color: theme.colorScheme.onSurface.withValues(alpha: 0.5),
            ),
            const SizedBox(height: 12),
            Text(
              localizations.no_translation,
              style: theme.textTheme.titleSmall?.copyWith(
                color: theme.colorScheme.onSurface.withValues(alpha: 0.7),
              ),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }
}
