import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_pecha/core/extensions/context_ext.dart';
import 'package:flutter_pecha/features/home/presentation/providers/verse_of_day_provider.dart';
import 'package:flutter_pecha/features/home/presentation/utils/verse_home_widget.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Keeps the Verse of the day home screen widget in step with the app: saves
/// today's verse whenever the week of verses loads, and the widget's labels
/// whenever the app language changes. Sits in the home shell, so it runs
/// whichever tab is open but not before sign-in or guest entry.
class VerseHomeWidgetSync extends ConsumerStatefulWidget {
  const VerseHomeWidgetSync({super.key, required this.child, this.writer});

  final Widget child;

  /// Defaults to [VerseHomeWidgetWriter.instance]; nothing is written where
  /// that is null (web, desktop, tests).
  final VerseHomeWidgetWriter? writer;

  @override
  ConsumerState<VerseHomeWidgetSync> createState() =>
      _VerseHomeWidgetSyncState();
}

class _VerseHomeWidgetSyncState extends ConsumerState<VerseHomeWidgetSync> {
  VerseHomeWidgetWriter? get _writer =>
      widget.writer ?? VerseHomeWidgetWriter.instance;

  @override
  void initState() {
    super.initState();
    if (_writer == null) return;
    ref.listenManual(recentVersesOfDayProvider, (_, _) => _sync());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // First run, and the app language (so the labels) changing.
    _sync();
  }

  void _sync() {
    final writer = _writer;
    if (writer == null || !mounted) return;
    final verses = ref
        .read(recentVersesOfDayProvider)
        .valueOrNull
        ?.fold((_) => null, (verses) => verses);
    final content = verseHomeWidgetContent(
      verses: verses ?? const [],
      now: DateTime.now(),
      l10n: context.l10n,
    );
    unawaited(writer.write(content));
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
