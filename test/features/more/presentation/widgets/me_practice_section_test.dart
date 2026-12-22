import 'package:flutter/material.dart';
import 'package:flutter_pecha/core/l10n/generated/app_localizations.dart';
import 'package:flutter_pecha/features/more/domain/entities/practice_day.dart';
import 'package:flutter_pecha/features/more/domain/entities/user_stats.dart';
import 'package:flutter_pecha/features/more/presentation/my_practice_screen.dart';
import 'package:flutter_pecha/features/more/presentation/widgets/me_links_card.dart';
import 'package:flutter_pecha/features/more/presentation/widgets/me_practice_section.dart';
import 'package:flutter_pecha/features/more/presentation/widgets/practice_month_grid.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

final _today = DateTime(2026, 12, 20);

const _member = UserStats(
  streak: StreakStats(current: 5, highest: 21, week: []),
  totalTimer: 70 * Duration.millisecondsPerHour + 15 * 60000,
  totalAccumulated: 78948,
  totalPracticeDays: 63,
  activeDays: 166,
  recitationsCompleted: 31,
  spacesJoined: 4,
);

const _newMember = UserStats(
  streak: StreakStats(current: 1, highest: 1, week: []),
  totalTimer: 0,
  totalAccumulated: 0,
  totalPracticeDays: 0,
  activeDays: 1,
);

Future<void> _pump(
  WidgetTester tester,
  UserStats stats, {
  PracticeDays? days = PracticeDays.empty,
}) async {
  tester.view.physicalSize = const Size(390, 1200);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      child: MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: SingleChildScrollView(
            child: Column(
              children: [
                MePracticeSection(stats: stats, days: days, today: _today),
                MeLinksCard(stats: stats),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

void main() {
  testWidgets('shows the streak, the month and what was counted', (
    tester,
  ) async {
    await _pump(
      tester,
      _member,
      days: PracticeDays(
        days: [
          PracticeDay(date: DateTime(2026, 11, 30)),
          PracticeDay(date: DateTime(2026, 12, 19)),
          PracticeDay(date: _today),
        ],
      ),
    );

    expect(find.text('5-day streak'), findsOneWidget);
    expect(
      find.text('Longest streak: 21 days · 166 days in all'),
      findsOneWidget,
    );
    expect(find.text('2 days'), findsOneWidget);
    expect(find.text('78,948'), findsOneWidget);
    expect(find.text('70 hr 15 min'), findsOneWidget);
    expect(find.text('31'), findsWidgets);
    expect(find.text('63'), findsOneWidget);
    expect(find.text('See all'), findsOneWidget);
  });

  testWidgets('a new member gets ways to start instead of zeros', (
    tester,
  ) async {
    await _pump(tester, _newMember);

    expect(find.text('Come back tomorrow for day 2'), findsOneWidget);
    expect(find.text('Count mantras on a mala'), findsOneWidget);
    expect(find.text('Time a meditation'), findsOneWidget);
    expect(find.text('Find an event to join'), findsOneWidget);
    expect(find.text('Mantras counted'), findsNothing);
    expect(find.text('See all'), findsNothing);
    expect(find.text('0'), findsNothing);
  });

  for (final total in ['Meditation time', 'Recitations finished']) {
    testWidgets('$total opens My practice', (tester) async {
      await _pump(tester, _member);

      await tester.tap(find.text(total));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));

      expect(find.byType(MyPracticeScreen), findsOneWidget);
    });
  }

  testWidgets('the share button is tappable up to its edges', (tester) async {
    await _pump(tester, _member);

    final button = tester.getRect(find.byType(IconButton));
    for (final point in [
      button.topRight + const Offset(-2, 2),
      button.bottomLeft + const Offset(2, -2),
    ]) {
      expect(
        tester.hitTestOnBinding(point).path.map((entry) => entry.target),
        contains(tester.renderObject(find.byType(IconButton))),
      );
    }
  });

  testWidgets('leaves the month out when its days are not known', (
    tester,
  ) async {
    await _pump(tester, _member, days: null);

    expect(find.text('5-day streak'), findsOneWidget);
    expect(find.byType(PracticeMonthGrid), findsNothing);
  });

  testWidgets('lists show how many are in them, and nothing for none', (
    tester,
  ) async {
    await _pump(tester, _member);

    expect(find.text('My spaces'), findsOneWidget);
    expect(find.text('4'), findsWidgets);
    expect(find.text('Bookmarks'), findsOneWidget);
    expect(find.text('0'), findsNothing);
  });

  for (final locale in AppLocalizations.supportedLocales) {
    testWidgets('fits a small phone with large text in $locale', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final l10n = await AppLocalizations.delegate.load(locale);
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            builder:
                (context, child) => MediaQuery.withClampedTextScaling(
                  minScaleFactor: 1.5,
                  maxScaleFactor: 1.5,
                  child: Localizations.override(
                    context: context,
                    delegates: [_Fixed(l10n)],
                    child: child,
                  ),
                ),
            home: Scaffold(
              body: SingleChildScrollView(
                child: Column(
                  children: [
                    MePracticeSection(
                      stats: _member,
                      days: PracticeDays.empty,
                      today: _today,
                    ),
                    const MeLinksCard(stats: _member),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      expect(tester.takeException(), isNull);
      expect(find.text(l10n.me_my_practice), findsOneWidget);
    });
  }
}

/// The app's strings for a locale Flutter itself may not support.
class _Fixed extends LocalizationsDelegate<AppLocalizations> {
  const _Fixed(this.l10n);

  final AppLocalizations l10n;

  @override
  bool isSupported(Locale locale) => true;

  @override
  Future<AppLocalizations> load(Locale locale) async => l10n;

  @override
  bool shouldReload(_Fixed old) => false;
}
