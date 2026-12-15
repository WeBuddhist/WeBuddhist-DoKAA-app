import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_pecha/core/config/locale/locale_notifier.dart';
import 'package:flutter_pecha/core/extensions/context_ext.dart';
import 'package:flutter_pecha/features/home/domain/utils/verse_of_day_dates.dart';
import 'package:flutter_pecha/features/home/presentation/providers/use_case_providers.dart';
import 'package:flutter_pecha/features/home/presentation/providers/verse_of_day_provider.dart';
import 'package:flutter_pecha/features/home/presentation/utils/verse_home_widget.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Keeps the Verse of the day home screen widget in step with the app: saves
/// today's verse whenever the week of verses loads, and the widget's labels
/// whenever the app language changes. Sits in the home shell, so it runs
/// whichever tab is open but not before sign-in or guest entry.
///
/// The week of verses is only fetched on start, pull-to-refresh and a
/// language change, so when the app comes back on a new local day this
/// fetches it too: otherwise the widget would keep asking to open the app.
class VerseHomeWidgetSync extends ConsumerStatefulWidget {
  const VerseHomeWidgetSync({
    super.key,
    required this.child,
    this.writer,
    this.now,
  });

  final Widget child;

  /// Defaults to [VerseHomeWidgetWriter.instance]; nothing is written where
  /// that is null (web, desktop, tests).
  final VerseHomeWidgetWriter? writer;

  /// The clock; [DateTime.now] by default.
  @visibleForTesting
  final DateTime Function()? now;

  @override
  ConsumerState<VerseHomeWidgetSync> createState() =>
      _VerseHomeWidgetSyncState();
}

class _VerseHomeWidgetSyncState extends ConsumerState<VerseHomeWidgetSync> {
  VerseHomeWidgetWriter? get _writer =>
      widget.writer ?? VerseHomeWidgetWriter.instance;

  DateTime _now() => (widget.now ?? DateTime.now)();

  AppLifecycleListener? _lifecycle;

  /// The local day the week of verses was last fetched for.
  late String _day;

  @override
  void initState() {
    super.initState();
    _day = verseOfDayDateKey(_now());
    if (_writer == null) return;
    ref.listenManual(recentVersesOfDayProvider, (_, _) => _sync());
    _lifecycle = AppLifecycleListener(onResume: _onResume);
  }

  @override
  void dispose() {
    _lifecycle?.dispose();
    super.dispose();
  }

  void _onResume() {
    final today = verseOfDayDateKey(_now());
    if (today == _day) return;
    _day = today;
    // The new week reaches [_sync] through the provider's stream. The
    // repository reports a failure instead of throwing; the widget then keeps
    // its prompt until the next start or pull-to-refresh.
    unawaited(
      ref
          .read(verseOfDayDomainRepositoryProvider)
          .refreshRecentVerses(
            language: ref.read(contentLanguageProvider),
            tradition: ref.read(verseOfDayTraditionProvider),
          ),
    );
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
      verses: verses,
      now: _now(),
      l10n: context.l10n,
    );
    unawaited(writer.write(content));
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
