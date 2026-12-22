import 'package:flutter/material.dart';
import 'package:flutter_pecha/core/l10n/generated/app_localizations.dart';
import 'package:flutter_pecha/core/localization/material_localizations_bo.dart';
import 'package:flutter_pecha/features/more/presentation/utils/practice_format.dart';
import 'package:flutter_test/flutter_test.dart';

Future<BuildContext> _context(WidgetTester tester, String language) async {
  late BuildContext context;
  await tester.pumpWidget(
    MaterialApp(
      locale: Locale(language),
      localizationsDelegates: const [
        AppLocalizations.delegate,
        MaterialLocalizationsBo.delegate,
        ...AppLocalizations.localizationsDelegates,
      ],
      supportedLocales: AppLocalizations.supportedLocales,
      home: Builder(
        builder: (c) {
          context = c;
          return const SizedBox();
        },
      ),
    ),
  );
  await tester.pump();
  tester.takeException(); // Flutter has no Cupertino strings in Tibetan.
  return context;
}

void main() {
  const hour = Duration.millisecondsPerHour;

  testWidgets('counts and times in English', (tester) async {
    final context = await _context(tester, 'en');

    expect(formatPracticeCount(context, 78948), '78,948');
    expect(formatPracticeTime(context, 1200 * hour), '1,200 hr');
    expect(formatPracticeTime(context, 70 * hour + hour ~/ 4), '70 hr 15 min');
    expect(formatPracticeTime(context, 0), '0 min');
    expect(formatPracticeTime(context, 10 * 1000), '1 min');
  });

  testWidgets('counts and times both use Tibetan digits in Tibetan', (
    tester,
  ) async {
    final context = await _context(tester, 'bo');

    expect(formatPracticeCount(context, 78948), '༧༨,༩༤༨');
    expect(formatPracticeTime(context, 1200 * hour), endsWith(' ༡,༢༠༠'));
    expect(
      formatPracticeTime(context, 70 * hour + hour ~/ 4),
      allOf(contains('༧༠'), endsWith('༡༥'), isNot(matches(RegExp('[0-9]')))),
    );
  });
}
