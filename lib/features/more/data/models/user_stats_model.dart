import 'package:flutter_pecha/features/more/domain/entities/user_stats.dart';

class UserStatsModel {
  final StreakStatsModel streak;
  final int totalTimer;
  final int totalAccumulated;
  final int totalPracticeDays;
  final int activeDays;
  final int recitationsCompleted;
  final int prayerRequests;
  final int prayedRequests;
  final int spacesJoined;
  final int bookmarks;
  final int savedReels;

  const UserStatsModel({
    required this.streak,
    required this.totalTimer,
    required this.totalAccumulated,
    required this.totalPracticeDays,
    this.activeDays = 0,
    this.recitationsCompleted = 0,
    this.prayerRequests = 0,
    this.prayedRequests = 0,
    this.spacesJoined = 0,
    this.bookmarks = 0,
    this.savedReels = 0,
  });

  /// The counts are 0 on a server, or in a stored copy, from before they were
  /// sent.
  factory UserStatsModel.fromJson(Map<String, dynamic> json) {
    int count(String key) => (json[key] as num?)?.toInt() ?? 0;

    return UserStatsModel(
      streak: StreakStatsModel.fromJson(
        json['streak'] as Map<String, dynamic>? ?? const {},
      ),
      totalTimer: (json['total_timer'] as num?)?.toInt() ?? 0,
      totalAccumulated: (json['total_accumulated'] as num?)?.toInt() ?? 0,
      totalPracticeDays: (json['total_practice_days'] as num?)?.toInt() ?? 0,
      activeDays: count('active_days'),
      recitationsCompleted: count('recitations_completed'),
      prayerRequests: count('prayer_requests'),
      prayedRequests: count('prayed_requests'),
      spacesJoined: count('spaces_joined'),
      bookmarks: count('bookmarks'),
      savedReels: count('saved_reels'),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'streak': streak.toJson(),
      'total_timer': totalTimer,
      'total_accumulated': totalAccumulated,
      'total_practice_days': totalPracticeDays,
      'active_days': activeDays,
      'recitations_completed': recitationsCompleted,
      'prayer_requests': prayerRequests,
      'prayed_requests': prayedRequests,
      'spaces_joined': spacesJoined,
      'bookmarks': bookmarks,
      'saved_reels': savedReels,
    };
  }

  UserStats toEntity() {
    return UserStats(
      streak: streak.toEntity(),
      totalTimer: totalTimer,
      totalAccumulated: totalAccumulated,
      totalPracticeDays: totalPracticeDays,
      activeDays: activeDays,
      recitationsCompleted: recitationsCompleted,
      prayerRequests: prayerRequests,
      prayedRequests: prayedRequests,
      spacesJoined: spacesJoined,
      bookmarks: bookmarks,
      savedReels: savedReels,
    );
  }
}

class StreakStatsModel {
  final int current;
  final int highest;
  final List<int> week;

  const StreakStatsModel({
    required this.current,
    required this.highest,
    required this.week,
  });

  factory StreakStatsModel.fromJson(Map<String, dynamic> json) {
    return StreakStatsModel(
      current: (json['current'] as num?)?.toInt() ?? 0,
      highest: (json['highest'] as num?)?.toInt() ?? 0,
      week:
          (json['week'] as List<dynamic>?)
              ?.map((day) => (day as num).toInt())
              .toList() ??
          const [],
    );
  }

  Map<String, dynamic> toJson() {
    return {'current': current, 'highest': highest, 'week': week};
  }

  StreakStats toEntity() {
    return StreakStats(current: current, highest: highest, week: week);
  }
}
