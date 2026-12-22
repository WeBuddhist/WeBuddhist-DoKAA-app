import 'package:flutter/material.dart';
import 'package:flutter_pecha/core/cache/screen_cache/screen_cache_notifier.dart';
import 'package:flutter_pecha/core/constants/app_assets.dart';
import 'package:flutter_pecha/core/error/failures.dart';
import 'package:flutter_pecha/core/l10n/generated/app_localizations.dart';
import 'package:flutter_pecha/features/more/domain/entities/practice_day.dart';
import 'package:flutter_pecha/features/more/domain/entities/user_stats.dart';
import 'package:flutter_pecha/features/more/presentation/my_practice_screen.dart';
import 'package:flutter_pecha/features/more/presentation/providers/practice_days_provider.dart';
import 'package:flutter_pecha/features/more/presentation/providers/user_stats_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fpdart/fpdart.dart';

final _today = DateTime(2026, 2, 10);

final _days = {
  2026: PracticeDays(
    days: [
      PracticeDay(date: DateTime(2026, 1, 30), accumulated: 108),
      PracticeDay(
        date: DateTime(2026, 2, 8),
        timerMs: 20 * Duration.millisecondsPerMinute,
        accumulated: 1080,
        recitationsCompleted: 1,
        planDaysCompleted: 1,
      ),
      PracticeDay(date: DateTime(2026, 2, 9)),
    ],
  ),
  2025: PracticeDays(days: [PracticeDay(date: DateTime(2025, 12, 31))]),
};

Future<void> _pump(
  WidgetTester tester, {
  int activeDays = 4,
  Either<Failure, PracticeDays> Function(int year)? days,
}) async {
  tester.view.physicalSize = const Size(390, 1200);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);

  final stats = UserStats(
    streak: const StreakStats(current: 2, highest: 2, week: []),
    totalTimer: 0,
    totalAccumulated: 1188,
    totalPracticeDays: 1,
    activeDays: activeDays,
  );
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        userStatsFutureProvider.overrideWith(
          () => ScreenCacheNotifier((ref, bind) => Right(stats)),
        ),
        practiceDaysProvider.overrideWith(
          () => AutoDisposeScreenCacheFamilyNotifier(
            (ref, year, bind) =>
                days?.call(year) ?? Right(_days[year] ?? PracticeDays.empty),
          ),
        ),
      ],
      child: MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: MyPracticeScreen(today: _today),
      ),
    ),
  );
  await tester.pump();
}

IconButton _arrow(WidgetTester tester, IconData icon) =>
    tester.widget<IconButton>(find.widgetWithIcon(IconButton, icon));

void main() {
  testWidgets('opens on this month and its last practiced day', (tester) async {
    await _pump(tester);

    expect(find.text('February 2026'), findsOneWidget);
    expect(find.text('2 days · 20 min · 1,080 mantras'), findsOneWidget);
    expect(find.text('February 9'), findsOneWidget);
    expect(
      find.text('You opened the app. Nothing was counted.'),
      findsOneWidget,
    );
  });

  testWidgets('tapping a day shows what was done on it', (tester) async {
    await _pump(tester);

    await tester.tap(find.bySemanticsLabel('February 8, Practiced'));
    await tester.pump();

    expect(find.text('February 8'), findsOneWidget);
    expect(find.text('20 min'), findsOneWidget);
    expect(find.text('1,080'), findsOneWidget);
    expect(find.text('Recitations finished'), findsOneWidget);
    expect(find.text('Plan days completed'), findsOneWidget);

    await tester.tap(find.bySemanticsLabel('February 3'));
    await tester.pump();
    expect(find.text('No practice this day'), findsOneWidget);
  });

  testWidgets('a day to come cannot be tapped', (tester) async {
    await _pump(tester);

    await tester.tap(find.text('11'), warnIfMissed: false);
    await tester.pump();

    expect(find.text('February 9'), findsOneWidget);
    expect(find.text('February 11'), findsNothing);
  });

  testWidgets('goes back as far as there is practice, and no further', (
    tester,
  ) async {
    await _pump(tester);
    expect(_arrow(tester, AppAssets.caretRight).onPressed, isNull);

    // January, then December of the year before, which loads on its own.
    for (final month in ['January 2026', 'December 2025']) {
      await tester.tap(find.byIcon(AppAssets.caretLeft));
      await tester.pump();
      await tester.pump();
      expect(find.text(month), findsOneWidget);
    }

    expect(_arrow(tester, AppAssets.caretLeft).onPressed, isNull);
    expect(_arrow(tester, AppAssets.caretRight).onPressed, isNotNull);
  });

  testWidgets('stays in this year when every day is in it', (tester) async {
    await _pump(tester, activeDays: 3);

    await tester.tap(find.byIcon(AppAssets.caretLeft));
    await tester.pump();

    expect(find.text('January 2026'), findsOneWidget);
    expect(_arrow(tester, AppAssets.caretLeft).onPressed, isNull);
  });

  testWidgets('a bar of the year opens its month', (tester) async {
    await _pump(tester);

    await tester.tap(find.bySemanticsLabel('January 2026, 1 day'));
    await tester.pump();

    expect(find.text('January 30'), findsOneWidget);
  });

  testWidgets('days that could not be loaded offer a retry, not an empty '
      'month', (tester) async {
    var offline = true;
    await _pump(
      tester,
      days:
          (year) =>
              offline
                  ? const Left(NetworkFailure('offline'))
                  : Right(_days[year]!),
    );
    expect(find.text('No practice this day'), findsNothing);

    offline = false;
    await tester.tap(find.text('Try again'));
    await tester.pump();
    await tester.pump();

    expect(find.text('February 9'), findsOneWidget);
  });
}
