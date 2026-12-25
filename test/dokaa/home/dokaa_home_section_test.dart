import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_pecha/core/l10n/generated/app_localizations.dart';
import 'package:flutter_pecha/core/localization/cupertino_localizations_bo.dart';
import 'package:flutter_pecha/core/localization/material_localizations_bo.dart';
import 'package:flutter_pecha/dokaa/calendar/dokaa_calendar_providers.dart';
import 'package:flutter_pecha/dokaa/calendar/dokaa_day_card.dart';
import 'package:flutter_pecha/dokaa/calendar/dokaa_festival.dart';
import 'package:flutter_pecha/dokaa/calendar/dokaa_festival_widgets.dart';
import 'package:flutter_pecha/dokaa/home/dokaa_home_section.dart';
import 'package:flutter_pecha/features/calendar/presentation/providers/tibetan_calendar_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

final _sample = DokaaFestivalList.parse(
  File('brand/dokaa/assets/festivals.json').readAsStringSync(),
);

Future<int Function()> _pump(
  WidgetTester tester, {
  DokaaFestivalList? list,
  String language = 'en',
  double textScale = 1,
}) async {
  tester.view.physicalSize = const Size(320, 1600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  var opened = 0;
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        dokaaFestivalListProvider.overrideWith((ref) => list ?? _sample),
      ],
      child: MaterialApp(
        locale: Locale(language),
        localizationsDelegates: const [
          MaterialLocalizationsBo.delegate,
          CupertinoLocalizationsBo.delegate,
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: const [Locale('en'), Locale('hi'), Locale('bo')],
        builder:
            (context, child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: TextScaler.linear(textScale)),
              child: child!,
            ),
        home: Scaffold(
          body: SingleChildScrollView(
            child: DokaaHomeSection(onOpenCalendar: () => opened++),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return () => opened;
}

void main() {
  testWidgets('shows today and only the next festival', (tester) async {
    await _pump(tester);
    final today = dateOnly(DateTime.now());

    expect(tester.widget<DokaaDayCard>(find.byType(DokaaDayCard)).date, today);
    final container = ProviderScope.containerOf(
      tester.element(find.byType(DokaaHomeSection)),
    );
    final next = container.read(dokaaUpcomingFestivalsProvider(today)).first;
    final card = tester.widget<DokaaFestivalCard>(
      find.byType(DokaaFestivalCard),
    );
    expect(card.date.festival.id, next.festival.id);
    expect(find.byType(DokaaSampleNotice), findsOneWidget);
  });

  testWidgets('today and See all open the calendar', (tester) async {
    final opened = await _pump(tester);
    await tester.tap(find.byType(DokaaDayCard));
    await tester.tap(find.text('See all'));
    expect(opened(), 2);
  });

  testWidgets('an approved list has no sample notice', (tester) async {
    await _pump(
      tester,
      list: DokaaFestivalList(festivals: _sample.festivals, isSample: false),
    );
    expect(find.byType(DokaaFestivalCard), findsOneWidget);
    expect(find.byType(DokaaSampleNotice), findsNothing);
  });

  testWidgets('without festivals only today shows', (tester) async {
    await _pump(
      tester,
      list: const DokaaFestivalList(festivals: [], isSample: true),
    );
    expect(find.byType(DokaaDayCard), findsOneWidget);
    expect(find.text('Upcoming festivals'), findsNothing);
  });

  for (final language in ['en', 'hi', 'bo']) {
    testWidgets('fits a small phone with large text in $language', (
      tester,
    ) async {
      // Any overflow fails the test.
      await _pump(tester, language: language, textScale: 1.5);
      expect(find.byType(DokaaFestivalCard), findsOneWidget);
    });
  }
}
