import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_pecha/core/constants/app_assets.dart';
import 'package:flutter_pecha/core/l10n/generated/app_localizations.dart';
import 'package:flutter_pecha/core/localization/material_localizations_bo.dart';
import 'package:flutter_pecha/core/theme/app_colors.dart';
import 'package:flutter_pecha/features/plans/presentation/widgets/plan_navigation/plan_audio_player_bar.dart';
import 'package:flutter_pecha/features/plans/presentation/widgets/plan_navigation/plan_audio_progress.dart';
import 'package:flutter_pecha/features/plans/presentation/widgets/plan_navigation/plan_audio_seek_track.dart';
import 'package:flutter_pecha/features/plans/presentation/widgets/plan_navigation/plan_segment_audio_controller.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late PlanSegmentAudioController controller;

  setUp(() {
    PlanSegmentAudioController.preferredSpeed = 1.0;
    PlanSegmentAudioController.preferredRepeat = false;
    controller = PlanSegmentAudioController(
      url: 'https://cdn/a.mp3',
      startMs: 0,
      endMs: null,
      onSegmentComplete: () {},
    );
  });

  tearDown(() async {
    PlanSegmentAudioController.preferredSpeed = 1.0;
    PlanSegmentAudioController.preferredRepeat = false;
    controller.dispose();
  });

  testWidgets('plan tasks show the times and speed, without a title pill', (
    tester,
  ) async {
    controller.progress.value = const PlanAudioProgress(
      position: Duration(seconds: 54),
      duration: Duration(minutes: 2, seconds: 40),
    );

    await tester.pumpWidget(_host(PlanAudioPlayerBar(controller: controller)));

    expect(find.text('0:54'), findsOneWidget);
    expect(find.text('2:40'), findsOneWidget);
    expect(find.text('1.0×'), findsOneWidget);
    expect(find.byIcon(AppAssets.repeat), findsOneWidget);
    expect(find.byIcon(AppAssets.speakerSimpleHigh), findsNothing);
    expect(find.byType(Slider), findsNothing);
  });

  group('seeking', () {
    // 2:40 long, so the length is known before anything loads.
    late PlanSegmentAudioController slice;
    setUp(() {
      slice = PlanSegmentAudioController(
        url: 'https://cdn/a.mp3',
        startMs: 0,
        endMs: 160000,
        onSegmentComplete: () {},
      );
    });
    tearDown(() => slice.dispose());

    /// The point on the track for [fraction], as the painter places it.
    Offset at(WidgetTester tester, double fraction) {
      final box = tester.getRect(find.byType(PlanAudioSeekTrack));
      return Offset(box.left + 6 + (box.width - 12) * fraction, box.center.dy);
    }

    testWidgets('a tap jumps to that spot', (tester) async {
      await tester.pumpWidget(_host(PlanAudioPlayerBar(controller: slice)));

      await tester.tapAt(at(tester, 0.5));
      await tester.pumpAndSettle();

      expect(slice.progress.value.position, const Duration(seconds: 80));
      expect(find.text('1:20'), findsOneWidget);
    });

    testWidgets('a drag shows the held time, then jumps on release', (
      tester,
    ) async {
      await tester.pumpWidget(_host(PlanAudioPlayerBar(controller: slice)));

      final gesture = await tester.startGesture(at(tester, 0.25));
      await gesture.moveTo(at(tester, 0.4));
      await gesture.moveTo(at(tester, 0.75));
      await tester.pumpAndSettle();

      // Left clock and bubble both follow the finger; playback has not moved.
      expect(find.text('2:00'), findsNWidgets(2));
      expect(slice.progress.value.position, Duration.zero);

      await gesture.up();
      await tester.pumpAndSettle();

      expect(slice.progress.value.position, const Duration(seconds: 120));
      // Bubble gone, clock stays.
      expect(find.text('2:00'), findsOneWidget);
    });

    testWidgets('the far edge stops just short of the end', (tester) async {
      await tester.pumpWidget(_host(PlanAudioPlayerBar(controller: slice)));

      await tester.tapAt(at(tester, 1));
      await tester.pumpAndSettle();

      expect(
        slice.progress.value.position,
        const Duration(seconds: 160) - planSeekEndGuard,
      );
    });

    testWidgets('does nothing before the length is known', (tester) async {
      // The shared controller plays a whole file that has not loaded.
      await tester.pumpWidget(_host(PlanAudioPlayerBar(controller: controller)));

      await tester.tapAt(at(tester, 0.5));
      await tester.pumpAndSettle();

      expect(controller.progress.value.position, Duration.zero);
      expect(find.text('0:00'), findsNWidgets(2));
    });

    testWidgets('does nothing without a controller', (tester) async {
      await tester.pumpWidget(_host(const PlanAudioPlayerBar(controller: null)));

      await tester.tapAt(at(tester, 0.5));
      await tester.pumpAndSettle();

      expect(find.text('0:00'), findsNWidgets(2));
    });

    testWidgets('a drag the system cancels lands where it was', (
      tester,
    ) async {
      // Flutter ends an accepted drag on a cancelled pointer, as the
      // Material slider does: the spot shown is the spot kept.
      await tester.pumpWidget(_host(PlanAudioPlayerBar(controller: slice)));

      final gesture = await tester.startGesture(at(tester, 0.25));
      await gesture.moveTo(at(tester, 0.75));
      await tester.pumpAndSettle();

      await gesture.cancel();
      await tester.pumpAndSettle();

      expect(slice.progress.value.position, const Duration(seconds: 120));
      expect(find.text('2:00'), findsOneWidget);
    });

    testWidgets('a press cancelled before it moves does not seek', (
      tester,
    ) async {
      await tester.pumpWidget(_host(PlanAudioPlayerBar(controller: slice)));

      final gesture = await tester.startGesture(at(tester, 0.75));
      // The press shows once the tap's press timeout runs out.
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('2:00'), findsNWidgets(2));

      await gesture.cancel();
      await tester.pumpAndSettle();

      expect(slice.progress.value.position, Duration.zero);
      expect(find.text('2:00'), findsNothing);
    });

    testWidgets('losing the recording mid-drag drops the held spot', (
      tester,
    ) async {
      await tester.pumpWidget(_host(PlanAudioPlayerBar(controller: slice)));

      final gesture = await tester.startGesture(at(tester, 0.25));
      await gesture.moveTo(at(tester, 0.75));
      await tester.pumpAndSettle();

      // The recording changes under the finger: the bar loses its controller.
      await tester.pumpWidget(_host(const PlanAudioPlayerBar(controller: null)));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('2:00'), findsNothing);

      await gesture.up();
      await tester.pumpAndSettle();
      expect(slice.progress.value.position, Duration.zero);
    });

    testWidgets('still seeks to the right spot with large text', (
      tester,
    ) async {
      await tester.pumpWidget(
        _host(
          PlanAudioPlayerBar(controller: slice),
          width: 320,
          textScaler: const TextScaler.linear(2),
        ),
      );
      expect(tester.takeException(), isNull);

      await tester.tapAt(at(tester, 0.5));
      await tester.pumpAndSettle();

      expect(slice.progress.value.position, const Duration(seconds: 80));
    });

    testWidgets('Tibetan shows Tibetan digits in the bubble and clock', (
      tester,
    ) async {
      await tester.pumpWidget(
        _host(PlanAudioPlayerBar(controller: slice), locale: const Locale('bo')),
      );
      await tester.pumpAndSettle();

      final gesture = await tester.startGesture(at(tester, 0.25));
      await gesture.moveTo(at(tester, 0.75));
      await tester.pumpAndSettle();

      // 2:00 in Tibetan digits, on the clock and in the bubble.
      expect(find.text('༢:༠༠'), findsNWidgets(2));
      await gesture.up();
      await tester.pumpAndSettle();
    });

    for (final (brightness, bubble, text) in [
      (Brightness.light, AppColors.seekBubble, AppColors.seekBubbleText),
      (Brightness.dark, AppColors.seekBubbleDark, AppColors.seekBubbleTextDark),
    ]) {
      testWidgets('the bubble uses its ${brightness.name} colours', (
        tester,
      ) async {
        await tester.pumpWidget(
          _host(PlanAudioPlayerBar(controller: slice), brightness: brightness),
        );

        final gesture = await tester.startGesture(at(tester, 0.25));
        await gesture.moveTo(at(tester, 0.75));
        await tester.pumpAndSettle();

        final label = find.descendant(
          of: find.byType(PlanAudioSeekTrack),
          matching: find.text('2:00'),
        );
        final box = tester.widget<DecoratedBox>(
          find.ancestor(of: label, matching: find.byType(DecoratedBox)).first,
        );
        expect((box.decoration as BoxDecoration).color, bubble);
        expect(tester.widget<Text>(label).style!.color, text);

        await gesture.up();
        await tester.pumpAndSettle();
      });
    }
  });

  group('screen reader', () {
    late PlanSegmentAudioController slice;
    setUp(() {
      slice = PlanSegmentAudioController(
        url: 'https://cdn/a.mp3',
        startMs: 0,
        endMs: 160000,
        onSegmentComplete: () {},
      );
    });
    tearDown(() => slice.dispose());

    Finder slider() => find.bySemanticsLabel('Playback position');

    testWidgets('reads as a slider with the time of the length', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(_host(PlanAudioPlayerBar(controller: slice)));

      expect(
        tester.getSemantics(slider()),
        matchesSemantics(
          label: 'Playback position',
          value: '0:00 of 2:40',
          increasedValue: '0:10 of 2:40',
          decreasedValue: '0:00 of 2:40',
          isSlider: true,
          hasEnabledState: true,
          isEnabled: true,
          hasIncreaseAction: true,
          hasDecreaseAction: true,
        ),
      );
      handle.dispose();
    });

    testWidgets('swipe up and down move ten seconds', (tester) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(_host(PlanAudioPlayerBar(controller: slice)));
      final node = find.semantics.byLabel('Playback position');

      tester.semantics.increase(node);
      tester.semantics.increase(node);
      await tester.pumpAndSettle();
      expect(slice.progress.value.position, const Duration(seconds: 20));

      tester.semantics.decrease(node);
      await tester.pumpAndSettle();
      expect(slice.progress.value.position, const Duration(seconds: 10));
      expect(
        tester.getSemantics(slider()),
        matchesSemantics(
          label: 'Playback position',
          value: '0:10 of 2:40',
          increasedValue: '0:20 of 2:40',
          decreasedValue: '0:00 of 2:40',
          isSlider: true,
          hasEnabledState: true,
          isEnabled: true,
          hasIncreaseAction: true,
          hasDecreaseAction: true,
        ),
      );
      handle.dispose();
    });

    testWidgets('offers no actions before the length is known', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(_host(PlanAudioPlayerBar(controller: controller)));

      expect(
        tester.getSemantics(slider()),
        matchesSemantics(
          label: 'Playback position',
          value: '0:00 of 0:00',
          isSlider: true,
          hasEnabledState: true,
        ),
      );
      handle.dispose();
    });
  });

  group('planSeekFractionAt', () {
    test('the inset ends map to 0 and 1', () {
      expect(planSeekFractionAt(6, 112), 0);
      expect(planSeekFractionAt(106, 112), 1);
      expect(planSeekFractionAt(56, 112), 0.5);
    });

    test('outside the track clamps', () {
      expect(planSeekFractionAt(-20, 112), 0);
      expect(planSeekFractionAt(500, 112), 1);
    });

    test('a track narrower than the thumb does not divide by zero', () {
      expect(planSeekFractionAt(3, 0), 0);
      expect(planSeekFractionAt(3, 6), 0);
      expect(planSeekFractionAt(5, 10), 0);
    });
  });

  testWidgets('a long recording title is ellipsized', (tester) async {
    const title = 'Tibetan · Monk chanting recorded at the monastery hall';
    await tester.pumpWidget(
      _host(
        PlanAudioPlayerBar(
          controller: controller,
          versionTitle: title,
          onVersionTap: () {},
        ),
        width: 320,
      ),
    );

    final text = tester.widget<Text>(find.text(title));
    expect(text.maxLines, 1);
    expect(text.overflow, TextOverflow.ellipsis);
    expect(find.byIcon(AppAssets.caretUp), findsOneWidget);
    expect(find.text('1.0×'), findsOneWidget);
  });

  testWidgets('the speed control opens a picker that applies live', (
    tester,
  ) async {
    await tester.pumpWidget(_host(PlanAudioPlayerBar(controller: controller)));

    await tester.tap(find.text('1.0×'));
    await tester.pumpAndSettle();

    expect(find.text('Playback speed'), findsOneWidget);
    expect(find.text('1.00×'), findsOneWidget);
    expect(find.text('Normal'), findsOneWidget);

    await tester.tap(find.text('1.25'));
    await tester.pump();

    expect(controller.speed, 1.25);
    // The sheet's reading, and the bar's label behind it.
    expect(find.text('1.25×'), findsNWidgets(2));
    expect(find.text('Playback speed'), findsOneWidget);

    await tester.tap(find.byIcon(AppAssets.x));
    await tester.pumpAndSettle();

    expect(find.text('1.25×'), findsOneWidget);
    expect(find.text('Playback speed'), findsNothing);
  });

  testWidgets('plus and minus step the speed by 0.01', (tester) async {
    await tester.pumpWidget(_host(PlanAudioPlayerBar(controller: controller)));

    await tester.tap(find.text('1.0×'));
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(AppAssets.plus));
    await tester.pump();
    expect(controller.speed, closeTo(1.01, 0.001));
    // The sheet's reading, and the bar's label behind it.
    expect(find.text('1.01×'), findsNWidgets(2));
    expect(find.text('Playback speed'), findsOneWidget);

    await tester.tap(find.byIcon(AppAssets.minus));
    await tester.pump();
    expect(controller.speed, closeTo(1.0, 0.001));
    expect(find.text('1.00×'), findsOneWidget);
  });

  testWidgets('repeat starts off and loops until tapped again', (tester) async {
    await tester.pumpWidget(_host(PlanAudioPlayerBar(controller: controller)));

    final context = tester.element(find.byType(PlanAudioPlayerBar));
    final onSurface = Theme.of(context).colorScheme.onSurface;
    final surface = Theme.of(context).colorScheme.surface;

    Icon repeatIcon() => tester.widget<Icon>(find.byIcon(AppAssets.repeat));

    expect(controller.repeat, isFalse);
    expect(repeatIcon().color, onSurface);

    await tester.tap(find.byIcon(AppAssets.repeat));
    await tester.pump();

    expect(controller.repeat, isTrue);
    expect(repeatIcon().color, surface);
    expect(
      find.byWidgetPredicate(
        (widget) =>
            widget is Container &&
            widget.decoration is BoxDecoration &&
            (widget.decoration as BoxDecoration).shape == BoxShape.circle,
      ),
      findsOneWidget,
    );

    final next = PlanSegmentAudioController(
      url: 'https://cdn/b.mp3',
      startMs: 0,
      endMs: null,
      onSegmentComplete: () {},
    );
    addTearDown(next.dispose);
    expect(next.repeat, isTrue);

    await tester.tap(find.byIcon(AppAssets.repeat));
    await tester.pump();

    expect(controller.repeat, isFalse);
    expect(next.repeat, isFalse);
    expect(repeatIcon().color, onSurface);
  });

  testWidgets('repeat is remembered before a recording has started', (
    tester,
  ) async {
    await tester.pumpWidget(_host(const PlanAudioPlayerBar(controller: null)));

    await tester.tap(find.byIcon(AppAssets.repeat));
    await tester.pump();

    expect(PlanSegmentAudioController.preferredRepeat, isTrue);
    expect(controller.repeat, isTrue);
  });

  testWidgets('a narrow track still paints when the clocks take the width', (
    tester,
  ) async {
    controller.progress.value = const PlanAudioProgress(
      position: Duration(hours: 10, minutes: 10, seconds: 10),
      duration: Duration(hours: 12, minutes: 34, seconds: 56),
    );

    await tester.pumpWidget(
      _host(
        PlanAudioPlayerBar(controller: controller),
        width: 280,
        textScaler: const TextScaler.linear(2.5),
      ),
    );

    expect(tester.takeException(), isNull);
    expect(find.text('10:10:10'), findsOneWidget);
    expect(find.text('12:34:56'), findsOneWidget);

    final painted = tester.widget<CustomPaint>(
      find.descendant(
        of: find.byType(PlanAudioPlayerBar),
        matching: find.byType(CustomPaint),
      ),
    );
    final canvas = Canvas(ui.PictureRecorder());
    expect(
      () => painted.painter!.paint(canvas, const Size(4, 16)),
      returnsNormally,
    );
    expect(() => painted.painter!.paint(canvas, Size.zero), returnsNormally);
  });

  testWidgets('the speed sheet scrolls on a short screen', (tester) async {
    tester.view.physicalSize = const Size(800, 200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      _host(
        PlanAudioPlayerBar(controller: controller),
        textScaler: const TextScaler.linear(2.5),
      ),
    );

    await tester.tap(find.text('1.0×'));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('Playback speed'), findsOneWidget);
    expect(find.byType(Slider), findsOneWidget);

    await tester.scrollUntilVisible(
      find.text('Normal'),
      40,
      scrollable: find.byType(Scrollable),
    );
    expect(find.text('Normal'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

Widget _host(
  Widget child, {
  double width = 400,
  TextScaler textScaler = TextScaler.noScaling,
  Locale locale = const Locale('en'),
  Brightness brightness = Brightness.light,
}) {
  return MaterialApp(
    locale: locale,
    theme: ThemeData(brightness: brightness),
    localizationsDelegates: const [
      MaterialLocalizationsBo.delegate,
      ...AppLocalizations.localizationsDelegates,
    ],
    supportedLocales: AppLocalizations.supportedLocales,
    builder: (context, child) {
      return MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: textScaler),
        child: child!,
      );
    },
    home: Scaffold(body: Center(child: SizedBox(width: width, child: child))),
  );
}
