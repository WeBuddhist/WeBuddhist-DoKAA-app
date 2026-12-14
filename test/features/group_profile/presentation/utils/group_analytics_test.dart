import 'package:flutter_pecha/core/analytics/analytics_events.dart';
import 'package:flutter_pecha/features/group_profile/domain/entities/group_profile.dart';
import 'package:flutter_pecha/features/group_profile/presentation/utils/group_analytics.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../../core/analytics/recording_analytics_service.dart';

void main() {
  late RecordingAnalyticsService service;
  late GroupAnalytics analytics;

  setUp(() {
    service = RecordingAnalyticsService();
    analytics = GroupAnalytics(service);
  });

  test('a follow says how the group was joined when known', () {
    analytics.groupFollowed(
      groupId: 'g1',
      groupType: GroupType.community,
      via: 'event',
    );

    expect(service.events.single.properties, {
      'group_id': 'g1',
      'group_type': 'community',
      'via': 'event',
    });
  });

  test('join requests and accumulator joins have their own events', () {
    analytics.groupJoinRequested(groupId: 'g1');
    analytics.groupAccumulatorJoined(
      accumulatorId: 'a1',
      groupId: 'g1',
      source: 'group_page',
    );

    expect(service.eventNames, [
      AnalyticsEvents.groupJoinRequested,
      AnalyticsEvents.groupAccumulatorJoined,
    ]);
    expect(service.events.last.properties, {
      'accumulator_id': 'a1',
      'group_id': 'g1',
      'source': 'group_page',
    });
  });

  test('groupViewed carries the group and its type', () {
    analytics.groupViewed(groupId: 'g1', groupType: GroupType.page);

    expect(service.eventNames, [AnalyticsEvents.groupViewed]);
    expect(service.events.single.properties, {
      'group_id': 'g1',
      'group_type': 'page',
      'source': null,
    });
  });

  test('the Connect tab marks the group it opened by itself', () {
    analytics.groupViewed(
      groupId: 'g1',
      groupType: GroupType.community,
      source: GroupViewSource.connectTab,
    );

    expect(service.events.single.properties['source'], 'connect_tab');
  });

  test('group view sources are sent in snake_case', () {
    expect(GroupViewSource.values, [
      'connect_tab',
      'search',
      'discover',
      'my_groups',
      'feed',
      'event_page',
      'series_info',
      'home_live_events',
      'learn',
      'group_chat',
      'my_prayer_requests',
      'push',
      'deep_link',
      'deep_link_parent',
    ]);
  });

  test('only known group view sources are kept', () {
    expect(GroupViewSource.parse('search'), 'search');
    expect(GroupViewSource.parse('anything'), isNull);
    expect(GroupViewSource.parse(null), isNull);
  });

  test('groupTabViewed names the group and the tab', () {
    analytics.groupTabViewed(groupId: 'g1', tab: 'events');

    expect(service.eventNames, [AnalyticsEvents.groupTabViewed]);
    expect(service.events.single.properties, {
      'group_id': 'g1',
      'tab': 'events',
    });
  });

  test('follow and unfollow carry the group and its type', () {
    analytics.groupFollowed(groupId: 'g1', groupType: GroupType.community);
    analytics.groupUnfollowed(groupId: 'g1', groupType: GroupType.community);

    expect(service.eventNames, [
      AnalyticsEvents.groupFollowed,
      AnalyticsEvents.groupUnfollowed,
    ]);
    expect(service.events.last.properties, {
      'group_id': 'g1',
      'group_type': 'community',
    });
  });

  test('a personal collection opens with no group', () {
    analytics.recitationCollectionOpened(
      collectionId: 'c1',
      groupId: null,
      itemCount: 4,
    );

    expect(service.eventNames, [AnalyticsEvents.recitationCollectionOpened]);
    expect(service.events.single.properties, {
      'collection_id': 'c1',
      'group_id': null,
      'item_count': 4,
    });
  });

  test('item and collection completion carry progress and ids', () {
    analytics.recitationCollectionItemCompleted(
      collectionId: 'c1',
      groupId: 'g1',
      textId: 't9',
      completedCount: 4,
      itemCount: 4,
    );
    analytics.recitationCollectionCompleted(collectionId: 'c1', groupId: 'g1');

    expect(service.eventNames, [
      AnalyticsEvents.recitationCollectionItemCompleted,
      AnalyticsEvents.recitationCollectionCompleted,
    ]);
    expect(service.events.first.properties, {
      'collection_id': 'c1',
      'group_id': 'g1',
      'text_id': 't9',
      'completed_count': 4,
      'item_count': 4,
    });
    expect(service.events.last.properties, {
      'collection_id': 'c1',
      'group_id': 'g1',
    });
  });

  test('completions from an event page name the event', () {
    analytics.recitationCollectionItemCompleted(
      collectionId: 'c1',
      groupId: 'g1',
      textId: 't9',
      completedCount: 1,
      itemCount: 4,
      eventId: 'e1',
    );
    analytics.recitationCollectionCompleted(
      collectionId: 'c1',
      groupId: 'g1',
      eventId: 'e1',
    );

    expect(service.events.first.properties['event_id'], 'e1');
    expect(service.events.last.properties, {
      'collection_id': 'c1',
      'group_id': 'g1',
      'event_id': 'e1',
    });
  });
}
