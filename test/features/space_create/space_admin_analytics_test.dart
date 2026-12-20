import 'package:flutter_pecha/core/analytics/analytics_events.dart';
import 'package:flutter_pecha/features/practice/presentation/utils/practice_analytics.dart';
import 'package:flutter_pecha/features/space_create/presentation/utils/space_admin_analytics.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../core/analytics/recording_analytics_service.dart';

void main() {
  late RecordingAnalyticsService service;
  late SpaceAdminAnalytics analytics;

  setUp(() {
    service = RecordingAnalyticsService();
    analytics = SpaceAdminAnalytics(service);
  });

  test('a space tradition goes out by name, not the server code', () {
    analytics.spaceCreated(
      groupId: 's1',
      isPublic: true,
      traditionCode: 'chinese',
      languageCount: 2,
      customLogo: true,
      customBanner: false,
    );

    expect(service.events.single.properties, {
      AnalyticsProperties.groupId: 's1',
      AnalyticsProperties.isPublic: true,
      AnalyticsProperties.spaceTradition: 'mahayana',
      AnalyticsProperties.languageCount: 2,
      AnalyticsProperties.customLogo: true,
      AnalyticsProperties.customBanner: false,
    });
  });

  test('an edit says which parts changed', () {
    analytics.spaceUpdated(
      groupId: 's1',
      textsChanged: true,
      visibilityChanged: false,
      logoChanged: false,
      bannerChanged: true,
      traditionChanged: false,
      linksChanged: true,
    );

    expect(service.eventNames, [AnalyticsEvents.spaceUpdated]);
    expect(service.events.single.properties, {
      AnalyticsProperties.groupId: 's1',
      AnalyticsProperties.textsChanged: true,
      AnalyticsProperties.visibilityChanged: false,
      AnalyticsProperties.logoChanged: false,
      AnalyticsProperties.bannerChanged: true,
      AnalyticsProperties.traditionChanged: false,
      AnalyticsProperties.linksChanged: true,
    });
  });

  test('an accumulation is created, then updated, then deleted', () {
    analytics.groupAccumulatorSaved(
      isNew: true,
      groupId: 's1',
      accumulatorId: 'a1',
      targetCount: 100000,
      hasMantra: true,
      hasEndDate: false,
    );
    analytics.groupAccumulatorSaved(
      isNew: false,
      groupId: 's1',
      accumulatorId: 'a1',
      targetCount: null,
      hasMantra: false,
      hasEndDate: true,
    );
    analytics.groupAccumulatorDeleted(groupId: 's1', accumulatorId: 'a1');

    expect(service.eventNames, [
      AnalyticsEvents.groupAccumulatorCreated,
      AnalyticsEvents.groupAccumulatorUpdated,
      AnalyticsEvents.groupAccumulatorDeleted,
    ]);
    expect(service.events.first.properties, {
      AnalyticsProperties.groupId: 's1',
      AnalyticsProperties.groupAccumulatorId: 'a1',
      AnalyticsProperties.targetCount: 100000,
      AnalyticsProperties.hasMantra: true,
      AnalyticsProperties.hasEndDate: false,
    });
    expect(service.events.last.properties, {
      AnalyticsProperties.groupId: 's1',
      AnalyticsProperties.groupAccumulatorId: 'a1',
    });
  });

  test('deleting a space and asking for a mala carry the space', () {
    analytics.spaceDeleted(groupId: 's1');
    analytics.spaceMalaRequested(groupId: 's1', beadsPerRound: 108);

    expect(service.eventNames, [
      AnalyticsEvents.spaceDeleted,
      AnalyticsEvents.spaceMalaRequested,
    ]);
    expect(service.events.last.properties, {
      AnalyticsProperties.groupId: 's1',
      AnalyticsProperties.beadsPerRound: 108,
    });
  });

  group('chant books', () {
    late PracticeAnalytics practice;

    setUp(() => practice = PracticeAnalytics(service));

    test('a space chant book carries its space', () {
      practice.collectionCreated(
        collectionId: 'c1',
        itemCount: 0,
        hasImage: false,
        groupId: 's1',
      );
      practice.collectionDeleted(collectionId: 'c1', groupId: 's1');

      expect(
        service.events.map((e) => e.properties[AnalyticsProperties.groupId]),
        ['s1', 's1'],
      );
    });

    test('a personal collection has no space', () {
      practice.collectionCreated(
        collectionId: 'c2',
        itemCount: 3,
        hasImage: true,
      );
      practice.collectionDeleted(collectionId: 'c2');

      expect(
        service.events.any(
          (e) => e.properties.containsKey(AnalyticsProperties.groupId),
        ),
        isFalse,
      );
    });
  });
}
