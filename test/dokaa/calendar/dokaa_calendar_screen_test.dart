import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_pecha/core/l10n/generated/app_localizations.dart';
import 'package:flutter_pecha/core/localization/cupertino_localizations_bo.dart';
import 'package:flutter_pecha/core/localization/material_localizations_bo.dart';
import 'package:flutter_pecha/dokaa/calendar/dokaa_calendar_providers.dart';
import 'package:flutter_pecha/dokaa/calendar/dokaa_calendar_screen.dart';
import 'package:flutter_pecha/dokaa/calendar/dokaa_festival.dart';
import 'package:flutter_pecha/dokaa/calendar/dokaa_festival_widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// Set to a folder to save pictures of the screen there.
const _shots = String.fromEnvironment('DOKAA_SHOTS');

const _boundary = Key('shot');

Future<void> _loadFonts() async {
  final manifest =
      jsonDecode(await rootBundle.loadString('FontManifest.json')) as List;
  for (final family in manifest.cast<Map<String, dynamic>>()) {
    final loader = FontLoader(family['family'] as String);
    for (final font in family['fonts'] as List) {
      loader.addFont(rootBundle.load((font as Map)['asset'] as String));
    }
    await loader.load();
  }
  if (_shots.isEmpty) return;
  // Stand-ins for the web font the app downloads, for pictures only.
  for (final (family, file) in [
    ('ShotLatin', 'segoeui.ttf'),
    ('ShotHindi', 'Nirmala.ttc'),
  ]) {
    final font = File('C:/Windows/Fonts/$file');
    if (!font.existsSync()) continue;
    final bytes = font.readAsBytesSync();
    await (FontLoader(family)
      ..addFont(Future.value(ByteData.sublistView(bytes)))).load();
  }
}

/// The app's own theme downloads a web font, which tests can't.
ThemeData _theme(Brightness brightness) => ThemeData(
  brightness: brightness,
  fontFamily: 'ShotLatin',
  fontFamilyFallback: const ['ShotHindi', 'NotoSerifTibetanWB'],
);

Future<void> _pump(
  WidgetTester tester, {
  String language = 'en',
  Size size = const Size(412, 915),
  double textScale = 1,
  bool dark = false,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final locale = Locale(language);
  final list = DokaaFestivalList.parse(
    File('brand/dokaa/assets/festivals.json').readAsStringSync(),
  );
  await tester.pumpWidget(
    ProviderScope(
      overrides: [dokaaFestivalListProvider.overrideWith((ref) => list)],
      child: RepaintBoundary(
        key: _boundary,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          locale: locale,
          theme: _theme(dark ? Brightness.dark : Brightness.light),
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
          home: const DokaaCalendarScreen(asTab: true),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _shoot(WidgetTester tester, String name) async {
  if (_shots.isEmpty) return;
  await tester.runAsync(() async {
    for (final element in find.byType(Image).evaluate()) {
      await precacheImage((element.widget as Image).image, element);
    }
  });
  await tester.pumpAndSettle();
  await tester.runAsync(() async {
    final boundary = tester.renderObject<RenderRepaintBoundary>(
      find.byKey(_boundary),
    );
    final image = await boundary.toImage(pixelRatio: 1.5);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    File('$_shots/$name.png').writeAsBytesSync(bytes!.buffer.asUint8List());
  });
}

void main() {
  setUpAll(_loadFonts);

  for (final (language, title) in [
    ('en', 'Upcoming festivals'),
    ('hi', 'आगामी त्योहार'),
    ('bo', 'འབྱུང་འགྱུར་གྱི་དུས་ཆེན།'),
  ]) {
    testWidgets('lays out in $language', (tester) async {
      await _pump(tester, language: language, size: const Size(412, 1900));
      expect(find.text(title), findsOneWidget);
      expect(find.byType(DokaaFestivalCard), findsWidgets);
      await _shoot(tester, language);
    });

    testWidgets('fits a small phone with large text in $language', (
      tester,
    ) async {
      // Any overflow fails the test.
      await _pump(
        tester,
        language: language,
        size: const Size(320, 2600),
        textScale: 1.5,
      );
      expect(find.byType(DokaaFestivalCard), findsWidgets);
    });
  }

  testWidgets('lays out in dark mode', (tester) async {
    await _pump(tester, dark: true, size: const Size(412, 1900));
    expect(find.byType(DokaaFestivalCard), findsWidgets);
    await _shoot(tester, 'dark');
  });

  testWidgets('says the festivals are samples', (tester) async {
    await _pump(tester, size: const Size(412, 1900));
    expect(find.textContaining('Sample festivals'), findsOneWidget);
  });

  testWidgets('a festival opens its description', (tester) async {
    await _pump(tester, size: const Size(412, 1900));
    await tester.tap(find.text('Saga Dawa Düchen').last);
    await tester.pumpAndSettle();
    expect(find.textContaining('parinirvana'), findsOneWidget);
    await _shoot(tester, 'festival');
  });

  testWidgets('the arrows change the month and Today returns', (tester) async {
    await _pump(tester);
    final now = DateTime.now();
    final next = DateTime(now.year, now.month + 1);
    const months = [
      'January',
      'February',
      'March',
      'April',
      'May',
      'June',
      'July',
      'August',
      'September',
      'October',
      'November',
      'December',
    ];
    String title(DateTime d) => '${months[d.month - 1]} ${d.year}';

    expect(find.text(title(now)), findsOneWidget);
    await tester.tap(find.byIcon(Icons.chevron_right));
    await tester.pumpAndSettle();
    expect(find.text(title(next)), findsOneWidget);
    await tester.tap(find.text('Today').first);
    await tester.pumpAndSettle();
    expect(find.text(title(now)), findsOneWidget);
  });
}
