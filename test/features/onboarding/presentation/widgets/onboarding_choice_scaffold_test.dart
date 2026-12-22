import 'package:flutter/material.dart';
import 'package:flutter_pecha/core/l10n/generated/app_localizations.dart';
import 'package:flutter_pecha/features/onboarding/presentation/widgets/onboarding_choice_scaffold.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Future<void> pumpScaffold(
    WidgetTester tester, {
    VoidCallback? onBack,
    bool isSaving = false,
    bool continueEnabled = true,
    ThemeData? theme,
  }) {
    return tester.pumpWidget(
      MaterialApp(
        theme: theme,
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: OnboardingChoiceScaffold(
          stepIndex: 1,
          title: 'Title',
          options: const SizedBox(height: 40),
          onContinue: () {},
          onBack: onBack,
          isSaving: isSaving,
          continueEnabled: continueEnabled,
        ),
      ),
    );
  }

  testWidgets('the back chevron has a 48-tall tap target', (tester) async {
    var backCalls = 0;
    await pumpScaffold(tester, onBack: () => backCalls++);

    final target = find.ancestor(
      of: find.byIcon(Icons.chevron_left),
      matching: find.byType(GestureDetector),
    );
    final size = tester.getSize(target);
    expect(size.height, 48);
    expect(size.width, greaterThanOrEqualTo(40));

    // A tap at the corner of the target, well outside the 24 px glyph.
    await tester.tapAt(tester.getTopLeft(target) + const Offset(2, 2));
    expect(backCalls, 1);
  });

  testWidgets('Continue is dark in dark mode while nothing is chosen', (
    tester,
  ) async {
    for (final theme in [ThemeData.light(), ThemeData.dark()]) {
      await pumpScaffold(tester, theme: theme, continueEnabled: false);
      await tester.pumpAndSettle();
      final button = tester.widget<Material>(
        find
            .descendant(
              of: find.byType(ElevatedButton),
              matching: find.byType(Material),
            )
            .first,
      );
      expect(
        ThemeData.estimateBrightnessForColor(button.color!),
        theme.brightness,
      );
    }
  });

  testWidgets('the back chevron ignores taps while saving', (tester) async {
    var backCalls = 0;
    await pumpScaffold(tester, onBack: () => backCalls++, isSaving: true);

    await tester.tap(find.byIcon(Icons.chevron_left));
    expect(backCalls, 0);

    await pumpScaffold(tester, onBack: () => backCalls++);
    await tester.tap(find.byIcon(Icons.chevron_left));
    expect(backCalls, 1);
  });

  testWidgets('with a back chevron the bar and title sit 10 higher, as in '
      'Figma', (tester) async {
    await pumpScaffold(tester);
    final barWithout = tester.getCenter(find.byType(Row).first).dy;
    final titleWithout = tester.getTopLeft(find.text('Title')).dy;

    await pumpScaffold(tester, onBack: () {});
    final barWith = tester.getCenter(find.byType(Row).first).dy;
    final titleWith = tester.getTopLeft(find.text('Title')).dy;

    // Figma: the top bar is at 76 on language and display name, 66 on
    // tradition and live events; the title follows it.
    expect(barWith, barWithout - 10);
    expect(titleWith, titleWithout - 10);
  });

  testWidgets('the bar and title land on the Figma frame positions', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    tester.view.padding = const FakeViewPadding(top: 47, bottom: 34);
    addTearDown(tester.view.reset);

    await pumpScaffold(tester);
    expect(tester.getCenter(find.byType(Row).first).dy, 76 + 12);
    expect(tester.getTopLeft(find.text('Title')).dy, 144);

    await pumpScaffold(tester, onBack: () {});
    expect(tester.getCenter(find.byType(Row).first).dy, 66 + 12);
    expect(tester.getTopLeft(find.text('Title')).dy, 134);
  });
}
