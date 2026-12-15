import 'package:flutter/material.dart';
import 'package:flutter_pecha/core/analytics/analytics_events.dart';
import 'package:flutter_pecha/core/analytics/entry_analytics.dart';
import 'package:flutter_pecha/core/deep_linking/app_links_deep_link_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../analytics/recording_analytics_service.dart';
import '../router/holding_router.dart';

void main() {
  testWidgets('a tap on the verse widget opens the Home tab, as home_widget', (
    tester,
  ) async {
    final hold = ValueNotifier(false);
    addTearDown(hold.dispose);
    final router = buildHoldingRouter(
      hold,
      homeRoutes: [
        GoRoute(path: 'settings', builder: (_, _) => const Text('settings')),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    router.go('/home/settings');
    await tester.pumpAndSettle();
    expect(find.text('settings'), findsOneWidget);

    final service = RecordingAnalyticsService();
    int? selectedTab;
    AppLinksDeepLinkService.instance
      ..setAnalytics(EntryAnalytics(service))
      ..setTabSetter((index) => selectedTab = index)
      ..setRouter(router)
      ..handleLinkForTesting(
        Uri.parse('https://webuddhist.com/open/verse?homeWidget'),
      );
    await tester.pumpAndSettle();

    expect(find.text('home'), findsOneWidget);
    expect(selectedTab, 0);
    expect(service.eventNames, [AnalyticsEvents.deepLinkOpened]);
    expect(service.events.single.properties, {
      'source': 'home_widget',
      'route_kind': 'verse_of_day',
      'target_id': null,
    });
  });
}
