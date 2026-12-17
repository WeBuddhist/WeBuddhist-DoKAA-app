import 'package:flutter/material.dart';
import 'package:flutter_pecha/core/l10n/generated/app_localizations.dart';
import 'package:flutter_pecha/core/widgets/verified_tick.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> _pump(WidgetTester tester, {required bool isVerified}) {
  return tester.pumpWidget(
    MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(
        body: SizedBox(
          width: 120,
          child: SpaceNameWithTick(
            name: 'A very long space name that will not fit on one line',
            isVerified: isVerified,
          ),
        ),
      ),
    ),
  );
}

void main() {
  testWidgets('a verified space shows the tick with a Verified label', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await _pump(tester, isVerified: true);

    expect(find.byType(VerifiedTick), findsOneWidget);
    expect(find.bySemanticsLabel('Verified'), findsOneWidget);
    // The long name ellipsizes; the tick still fits beside it.
    expect(tester.takeException(), isNull);
    semantics.dispose();
  });

  testWidgets('an unverified space shows only the name', (tester) async {
    await _pump(tester, isVerified: false);

    expect(find.byType(VerifiedTick), findsNothing);
    expect(
      find.text('A very long space name that will not fit on one line'),
      findsOneWidget,
    );
  });
}
