import 'package:equatable/equatable.dart';

class StreakStats extends Equatable {
  final int current;
  final int highest;
  final List<int> week;

  const StreakStats({
    required this.current,
    required this.highest,
    required this.week,
  });

  @override
  List<Object?> get props => [current, highest, week];
}

class UserStats extends Equatable {
  final StreakStats streak;
  final int totalTimer;
  final int totalAccumulated;

  /// Plan days completed, not days practiced: those are [activeDays].
  final int totalPracticeDays;

  /// Every day the user was active, streak or not.
  final int activeDays;

  /// Chants finished, one per chant per day.
  final int recitationsCompleted;

  /// Prayer requests the user posted.
  final int prayerRequests;

  /// Other people's prayer requests the user prayed for, each once.
  final int prayedRequests;

  /// Spaces the user joined.
  final int spacesJoined;

  /// Bookmarks of every type.
  final int bookmarks;

  /// Saved reels the user can still watch.
  final int savedReels;

  const UserStats({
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

  static const empty = UserStats(
    streak: StreakStats(current: 0, highest: 0, week: []),
    totalTimer: 0,
    totalAccumulated: 0,
    totalPracticeDays: 0,
  );

  @override
  List<Object?> get props => [
    streak,
    totalTimer,
    totalAccumulated,
    totalPracticeDays,
    activeDays,
    recitationsCompleted,
    prayerRequests,
    prayedRequests,
    spacesJoined,
    bookmarks,
    savedReels,
  ];
}
