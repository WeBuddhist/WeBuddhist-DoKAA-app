import 'package:flutter/material.dart';
import 'package:flutter_pecha/core/cache/screen_cache/screen_cache_notifier.dart';
import 'package:flutter_pecha/core/config/locale/locale_notifier.dart';
import 'package:flutter_pecha/core/error/failures.dart';
import 'package:flutter_pecha/core/l10n/generated/app_localizations.dart';
import 'package:flutter_pecha/features/home/domain/entities/verse_of_day.dart';
import 'package:flutter_pecha/features/home/domain/repositories/home_repository.dart';
import 'package:flutter_pecha/features/home/presentation/providers/use_case_providers.dart';
import 'package:flutter_pecha/features/home/presentation/providers/verse_of_day_provider.dart';
import 'package:flutter_pecha/features/home/presentation/utils/verse_home_widget.dart';
import 'package:flutter_pecha/features/home/presentation/widgets/verse_home_widget_sync.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fpdart/fpdart.dart';

class _FixedContentLanguage extends StateNotifier<String>
    implements ContentLanguageNotifier {
  _FixedContentLanguage() : super('en');

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Repo extends Fake implements VerseOfDayRepositoryInterface {
  final refreshes = <String>[];

  @override
  Future<Either<Failure, Unit>> refreshRecentVerses({
    required String language,
    String? tradition,
  }) async {
    refreshes.add(language);
    return const Right(unit);
  }
}

class _NullPlatform implements VerseHomeWidgetPlatform {
  @override
  Future<void> save(String key, String value) async {}

  @override
  Future<void> reload() async {}
}

void main() {
  late _Repo repo;
  late DateTime now;

  Future<void> pump(WidgetTester tester) async {
    repo = _Repo();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          contentLanguageProvider.overrideWith(
            (ref) => _FixedContentLanguage(),
          ),
          verseOfDayTraditionProvider.overrideWithValue(null),
          verseOfDayDomainRepositoryProvider.overrideWithValue(repo),
          recentVersesOfDayProvider.overrideWith(
            () => ScreenCacheNotifier.fixed(const Right(<VerseOfDay>[])),
          ),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: VerseHomeWidgetSync(
            writer: VerseHomeWidgetWriter(platform: _NullPlatform()),
            now: () => now,
            child: const SizedBox(),
          ),
        ),
      ),
    );
  }

  Future<void> leaveAndReturn(WidgetTester tester) async {
    // Step by step, as a device does: the listener asserts each move.
    for (final state in const [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    await tester.pump();
  }

  testWidgets('coming back on the same day fetches nothing', (tester) async {
    now = DateTime(2026, 12, 15, 9);
    await pump(tester);

    now = DateTime(2026, 12, 15, 22);
    await leaveAndReturn(tester);

    expect(repo.refreshes, isEmpty);
  });

  testWidgets('coming back on a new day fetches its verses once', (
    tester,
  ) async {
    now = DateTime(2026, 12, 15, 22);
    await pump(tester);

    now = DateTime(2026, 12, 16, 7);
    await leaveAndReturn(tester);
    await leaveAndReturn(tester);

    expect(repo.refreshes, ['en']);
  });
}
