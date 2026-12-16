import 'package:flutter_pecha/core/analytics/analytics_events.dart';
import 'package:flutter_pecha/core/analytics/analytics_providers.dart';
import 'package:flutter_pecha/core/analytics/analytics_service.dart';
import 'package:flutter_pecha/core/analytics/analytics_tracking.dart';
import 'package:flutter_pecha/features/group_profile/domain/entities/group_profile.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Where a group page was opened from, carried as `source` on `group_viewed`.
///
/// Every opener but the Connect tab passes its value through
/// `AppRoutes.groupProfilePath`, which puts it in the route's `from` query.
abstract final class GroupViewSource {
  /// The Connect tab shows the member's space by itself; nobody picked it.
  static const String connectTab = 'connect_tab';

  /// A result of the space search.
  static const String search = 'search';

  /// A space the person has not joined, from a Discover list.
  static const String discover = 'discover';

  /// One of the person's own spaces, from a "my spaces" list.
  static const String myGroups = 'my_groups';

  /// The header of a post or practice card in a feed.
  static const String feed = 'feed';

  /// The host card on an event page.
  static const String eventPage = 'event_page';

  /// The author row on a series info page.
  static const String seriesInfo = 'series_info';

  /// The space's line under a live stream on Home.
  static const String homeLiveEvents = 'home_live_events';

  /// The publisher row on a reel in the Learn tab.
  static const String learn = 'learn';

  /// Back from a group chat that was opened without its space underneath.
  static const String groupChat = 'group_chat';

  /// The "posted in" row of one of the person's own prayer requests.
  static const String myPrayerRequests = 'my_prayer_requests';

  /// A push notification tap.
  static const String push = 'push';

  /// A link opened from outside the app, or tapped in a post or chat.
  static const String deepLink = 'deep_link';

  /// Put under a collection or accumulation link so Back lands on its space.
  /// It loads with the link, so the person may never have seen it.
  static const String deepLinkParent = 'deep_link_parent';

  static const List<String> values = [
    connectTab,
    search,
    discover,
    myGroups,
    feed,
    eventPage,
    seriesInfo,
    homeLiveEvents,
    learn,
    groupChat,
    myPrayerRequests,
    push,
    deepLink,
    deepLinkParent,
  ];

  /// [value] when it is a known source, else null. The route's query is free
  /// text, so it is checked before it reaches analytics.
  static String? parse(String? value) => values.contains(value) ? value : null;
}

/// Product analytics for groups and recitation collections: one method per
/// tracked action, so the event names and their property keys live in one
/// place. Every call fires and forgets; callers fire after the server
/// confirms, never optimistically.
class GroupAnalytics {
  const GroupAnalytics(this._analytics);

  final AnalyticsService _analytics;

  /// The group profile screen showed a group; fired once per visit.
  /// [source] only when the caller knows where the group was opened from.
  void groupViewed({
    required String groupId,
    required GroupType groupType,
    String? source,
  }) {
    _analytics.trackInBackground(AnalyticsEvents.groupViewed, {
      AnalyticsProperties.groupId: groupId,
      AnalyticsProperties.groupType: groupType.name,
      AnalyticsProperties.source: source,
    });
  }

  /// A tab of the group page settled on screen; [tab] is `posts`, `events`,
  /// `practices` or `members`.
  void groupTabViewed({required String groupId, required String tab}) {
    _analytics.trackInBackground(AnalyticsEvents.groupTabViewed, {
      AnalyticsProperties.groupId: groupId,
      AnalyticsProperties.tab: tab,
    });
  }

  /// The server confirmed the user now follows the group. [via] is how:
  /// `profile` or `discover` for the join button, or `event`, `series` or
  /// `accumulation` when joining one of those joined the group too.
  /// [groupType] is left out when the caller doesn't know it (a reel's
  /// space carries no type).
  void groupFollowed({
    required String groupId,
    required GroupType? groupType,
    String? via,
  }) {
    _analytics.trackInBackground(AnalyticsEvents.groupFollowed, {
      AnalyticsProperties.groupId: groupId,
      if (groupType != null) AnalyticsProperties.groupType: groupType.name,
      if (via != null) AnalyticsProperties.via: via,
    });
  }

  /// The server accepted a request to join a private group.
  void groupJoinRequested({required String groupId}) {
    _analytics.trackInBackground(AnalyticsEvents.groupJoinRequested, {
      AnalyticsProperties.groupId: groupId,
    });
  }

  /// The server confirmed the user joined a group accumulation. [source]
  /// names the screen the join button was on.
  void groupAccumulatorJoined({
    required String accumulatorId,
    required String groupId,
    String? source,
  }) {
    _analytics.trackInBackground(AnalyticsEvents.groupAccumulatorJoined, {
      AnalyticsProperties.accumulatorId: accumulatorId,
      AnalyticsProperties.groupId: groupId,
      if (source != null) AnalyticsProperties.source: source,
    });
  }

  void groupUnfollowed({
    required String groupId,
    required GroupType groupType,
  }) {
    _analytics.trackInBackground(AnalyticsEvents.groupUnfollowed, {
      AnalyticsProperties.groupId: groupId,
      AnalyticsProperties.groupType: groupType.name,
    });
  }

  /// A recitation collection screen showed its items; fired once per visit.
  /// [groupId] is null for the user's own collections.
  void recitationCollectionOpened({
    required String collectionId,
    required String? groupId,
    required int itemCount,
  }) {
    _analytics.trackInBackground(AnalyticsEvents.recitationCollectionOpened, {
      AnalyticsProperties.collectionId: collectionId,
      AnalyticsProperties.groupId: groupId,
      AnalyticsProperties.itemCount: itemCount,
    });
  }

  /// One item of a collection was confirmed complete for today. [eventId]
  /// when the collection was opened from an event page.
  void recitationCollectionItemCompleted({
    required String collectionId,
    required String? groupId,
    required String textId,
    required int completedCount,
    required int itemCount,
    String? eventId,
  }) {
    _analytics
        .trackInBackground(AnalyticsEvents.recitationCollectionItemCompleted, {
          AnalyticsProperties.collectionId: collectionId,
          AnalyticsProperties.groupId: groupId,
          AnalyticsProperties.textId: textId,
          AnalyticsProperties.completedCount: completedCount,
          AnalyticsProperties.itemCount: itemCount,
          if (eventId != null) AnalyticsProperties.eventId: eventId,
        });
  }

  /// The last item of a collection was completed; fired right after the
  /// item event. [eventId] as on the item event.
  void recitationCollectionCompleted({
    required String collectionId,
    required String? groupId,
    String? eventId,
  }) {
    _analytics
        .trackInBackground(AnalyticsEvents.recitationCollectionCompleted, {
          AnalyticsProperties.collectionId: collectionId,
          AnalyticsProperties.groupId: groupId,
          if (eventId != null) AnalyticsProperties.eventId: eventId,
        });
  }
}

final groupAnalyticsProvider = Provider<GroupAnalytics>((ref) {
  return GroupAnalytics(ref.watch(analyticsServiceProvider));
});
