import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_pecha/core/analytics/analytics_events.dart';
import 'package:flutter_pecha/core/analytics/analytics_providers.dart';
import 'package:flutter_pecha/core/l10n/generated/app_localizations.dart';
import 'package:flutter_pecha/features/learn/data/datasource/reels_remote_datasource.dart';
import 'package:flutter_pecha/features/learn/domain/entities/reel.dart';
import 'package:flutter_pecha/features/learn/presentation/providers/reels_providers.dart';
import 'package:flutter_pecha/features/learn/presentation/screens/learn_screen.dart';
import 'package:flutter_pecha/features/learn/presentation/utils/learn_analytics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/analytics/recording_analytics_service.dart';

/// A server with no reels: the visits open and close all the same.
class _EmptyFeed extends ReelsRemoteDatasource {
  _EmptyFeed() : super(dio: Dio());

  @override
  Future<ReelFeedPage> fetchFeed({
    required ReelFeedTab tab,
    String? cursor,
    int limit = 10,
    String? startPostId,
    List<String>? languages,
    String? translationLanguage,
  }) async => const ReelFeedPage(reels: []);

  @override
  Future<void> sendEvents(List<ReelEvent> events) async {}
}

/// The Learn events, short enough to compare as a list.
List<String> _learnEvents(RecordingAnalyticsService service) => [
  for (final e in service.events)
    if (e.name == AnalyticsEvents.learnFeedOpened)
      'opened ${e.properties['surface']} ${e.properties['entry']}'
    else if (e.name == AnalyticsEvents.learnFeedClosed)
      'closed ${e.properties['surface']} ${e.properties['reason']}'
    else if (e.name == AnalyticsEvents.learnTabSwitched)
      'switched ${e.properties['from']} > ${e.properties['to']} '
          '${e.properties['trigger']}',
];

Future<ProviderContainer> _pumpLearn(
  WidgetTester tester,
  RecordingAnalyticsService service, {
  ReelFeedTab tab = ReelFeedTab.forYou,
}) async {
  SharedPreferences.setMockInitialValues({});
  final remote = _EmptyFeed();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        analyticsServiceProvider.overrideWithValue(service),
        reelFeedTabProvider.overrideWith((ref) => tab),
        reelViewerSignedInProvider.overrideWithValue(true),
        reelsRemoteDatasourceProvider.overrideWithValue(remote),
        reelFeedProvider.overrideWith(
          (ref, tab) => ReelFeedNotifier(
            tab: tab,
            datasource: remote,
            translationLanguage: () => 'en',
          ),
        ),
      ],
      child: const MaterialApp(
        locale: Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: LearnScreen(),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return ProviderScope.containerOf(tester.element(find.byType(LearnScreen)));
}

/// What `setReelOpener` in main.dart does for a shared reel's link.
void _openReelLink(ProviderContainer container) {
  container.read(learnEntryProvider.notifier).state = LearnEntry.deepLink;
  container.read(reelFeedTabProvider.notifier).state = ReelFeedTab.forYou;
}

Future<void> _setLifecycle(
  WidgetTester tester,
  List<AppLifecycleState> states,
) async {
  for (final state in states) {
    tester.binding.handleAppLifecycleStateChanged(state);
  }
  await tester.pump();
}

void main() {
  testWidgets('a tab tap is one switch and one new visit', (tester) async {
    final service = RecordingAnalyticsService();
    await _pumpLearn(tester, service);

    await tester.tap(find.text('Following'));
    await tester.pumpAndSettle();

    expect(_learnEvents(service), [
      'opened learn_for_you tab',
      'switched learn_for_you > learn_following tap',
      'closed learn_for_you tab_switched',
      'opened learn_following tab_switch',
    ]);

    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a reel link switching Following to For you is tracked', (
    tester,
  ) async {
    final service = RecordingAnalyticsService();
    final container = await _pumpLearn(
      tester,
      service,
      tab: ReelFeedTab.following,
    );

    _openReelLink(container);
    await tester.pumpAndSettle();

    expect(_learnEvents(service), [
      'opened learn_following tab',
      'switched learn_following > learn_for_you deep_link',
      'closed learn_following tab_switched',
      'opened learn_for_you deep_link',
    ]);
    // Used up by this switch: it must not label a later visit.
    expect(container.read(learnEntryProvider), isNull);

    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a reel link with no visit open labels the next visit', (
    tester,
  ) async {
    final service = RecordingAnalyticsService();
    final container = await _pumpLearn(
      tester,
      service,
      tab: ReelFeedTab.following,
    );

    await _setLifecycle(tester, [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
    ]);
    // The link arrives while the app is in the background.
    _openReelLink(container);
    await tester.pump();
    await _setLifecycle(tester, [
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]);
    await tester.pumpAndSettle();

    expect(_learnEvents(service), [
      'opened learn_following tab',
      'closed learn_following app_background',
      'switched learn_following > learn_for_you deep_link',
      'opened learn_for_you deep_link',
    ]);
    expect(container.read(learnEntryProvider), isNull);

    await tester.pumpWidget(const SizedBox());
  });
}
