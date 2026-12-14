import 'package:flutter/material.dart';
import 'package:flutter_pecha/core/l10n/generated/app_localizations.dart';
import 'package:flutter_pecha/core/widgets/live_indicators.dart';
import 'package:flutter_pecha/features/group_profile/domain/entities/group_event.dart';
import 'package:flutter_pecha/features/home/presentation/providers/home_live_events_provider.dart';
import 'package:flutter_pecha/features/home/presentation/widgets/home_live_events_section.dart';
import 'package:flutter_pecha/features/home/presentation/widgets/verse_of_day_carousel.dart';
import 'package:flutter_pecha/shared/widgets/reusable_youtube_player.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> _pump(WidgetTester tester, AsyncValue<List<GroupEvent>> events) {
  return tester.pumpWidget(
    ProviderScope(
      overrides: [homeLiveEventsProvider.overrideWith((ref) => events)],
      child: MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: const Scaffold(
          body: SingleChildScrollView(child: HomeLiveEventsSection()),
        ),
      ),
    ),
  );
}

void main() {
  testWidgets('shows nothing while loading or when nothing is live', (
    tester,
  ) async {
    await _pump(tester, const AsyncValue.loading());
    expect(find.byType(HomeLiveEventCard), findsNothing);

    await _pump(tester, const AsyncValue.data([]));
    expect(find.byType(HomeLiveEventCard), findsNothing);
    expect(find.byType(LiveBadge), findsNothing);
  });

  testWidgets('leaves out an event whose session is over', (tester) async {
    await _pump(
      tester,
      AsyncValue.data([
        GroupEvent(
          id: 'over',
          groupId: 'g1',
          title: 'Over',
          endDate: DateTime.now().subtract(const Duration(days: 1)),
        ),
      ]),
    );
    expect(find.byType(HomeLiveEventCard), findsNothing);
  });

  testWidgets('one card for a live event, no page dots', (tester) async {
    await _pump(
      tester,
      const AsyncValue.data([
        GroupEvent(id: 'e1', groupId: 'g1', title: 'Morning prayers'),
      ]),
    );
    expect(find.byType(HomeLiveEventCard), findsOneWidget);
    expect(find.text('Live Events'), findsOneWidget);
    // The heading's blinking dot.
    expect(find.byType(LiveDot), findsOneWidget);
    expect(find.bySemanticsLabel('LIVE, Morning prayers'), findsOneWidget);
    expect(find.byType(VerseOfDayPageDots), findsNothing);
  });

  testWidgets('pages through several live events', (tester) async {
    await _pump(
      tester,
      const AsyncValue.data([
        GroupEvent(id: 'e1', groupId: 'g1', title: 'First'),
        GroupEvent(id: 'e2', groupId: 'g1', title: 'Second'),
      ]),
    );
    expect(find.byType(VerseOfDayPageDots), findsOneWidget);
    expect(find.bySemanticsLabel('LIVE, First'), findsOneWidget);

    await tester.drag(find.byType(PageView), const Offset(-500, 0));
    // The live dot never settles.
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.bySemanticsLabel('LIVE, Second'), findsOneWidget);
  });

  group('HomeLiveEventCard', () {
    const streamed = GroupEvent(
      id: 'e1',
      groupId: 'g1',
      title: 'Morning prayers',
      youtube: [
        GroupEventLink(
          id: 'l1',
          type: 'youtube',
          url: 'https://www.youtube.com/watch?v=dQw4w9WgXcQ',
          label: 'Live',
        ),
      ],
    );

    Future<void> pumpCard(WidgetTester tester, Widget card) {
      return tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          // Taller than the card needs, as a page with a longer line under
          // another event's stream is.
          home: Scaffold(body: SizedBox(height: 400, child: card)),
        ),
      );
    }

    testWidgets('only the card in view starts its stream', (tester) async {
      await pumpCard(tester, const HomeLiveEventCard(event: streamed));
      expect(find.byType(ReusableYoutubePlayer), findsNothing);
      expect(find.byIcon(Icons.play_arrow_rounded), findsOneWidget);
    });

    testWidgets('an event without a stream shows its picture only', (
      tester,
    ) async {
      var taps = 0;
      await pumpCard(
        tester,
        HomeLiveEventCard(
          event: const GroupEvent(id: 'e2', groupId: 'g1', title: 'Puja'),
          playing: true,
          onTap: () => taps++,
        ),
      );
      expect(find.byType(ReusableYoutubePlayer), findsNothing);
      expect(find.byIcon(Icons.volume_off_rounded), findsNothing);

      await tester.tap(find.byType(HomeLiveEventCard));
      expect(taps, 1);
    });

    testWidgets('shows the space avatar and title below, no description', (
      tester,
    ) async {
      var taps = 0;
      var spaceTaps = 0;
      await pumpCard(
        tester,
        HomeLiveEventCard(
          event: const GroupEvent(
            id: 'e3',
            groupId: 'g1',
            title: 'Morning prayers',
            description: 'Chanting the Heart Sutra',
            groupName: 'Sera Monastery',
          ),
          onTap: () => taps++,
          onSpaceTap: () => spaceTaps++,
        ),
      );
      expect(find.byType(HomeLiveEventInfo), findsOneWidget);
      expect(find.byType(CircleAvatar), findsOneWidget);
      expect(find.text('Morning prayers'), findsOneWidget);
      expect(find.text('Chanting the Heart Sutra'), findsNothing);
      expect(find.text('Sera Monastery'), findsNothing);

      // The line under the stream opens the space, not the event.
      await tester.tap(find.text('Morning prayers'));
      expect(spaceTaps, 1);
      expect(taps, 0);
    });

    testWidgets('the stream keeps its height when the page has room left', (
      tester,
    ) async {
      await pumpCard(
        tester,
        const HomeLiveEventCard(
          event: GroupEvent(id: 'e4', groupId: 'g1', title: 'Puja'),
        ),
      );
      final stream = find.descendant(
        of: find.byType(HomeLiveEventCard),
        matching: find.byType(ClipRRect),
      );
      expect(
        tester.getSize(stream.first).height,
        HomeLiveEventsSection.cardHeight,
      );
    });
  });

  testWidgets('pages are as tall as the stream plus its tallest line', (
    tester,
  ) async {
    await _pump(
      tester,
      const AsyncValue.data([
        GroupEvent(id: 'e1', groupId: 'g1', title: 'Short'),
        GroupEvent(
          id: 'e2',
          groupId: 'g1',
          title:
              'A much longer title that runs onto a second line for sure, '
              'and on past it, cut after the second line',
        ),
      ]),
    );
    final pages = tester.getSize(find.byType(PageView)).height;
    // 8 above the line, then two 20-tall title lines: more than the
    // 28-tall avatar.
    expect(pages, greaterThan(HomeLiveEventsSection.cardHeight + 8 + 28));
    expect(tester.takeException(), isNull);
  });

  testWidgets('the live dot holds still when motion is reduced', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MediaQuery(
        data: MediaQueryData(disableAnimations: true),
        child: Center(child: LiveDot()),
      ),
    );
    // Nothing left to animate.
    await tester.pumpAndSettle();
    expect(tester.getSize(find.byType(LiveDot)), const Size.square(20));
  });
}
