import 'package:equatable/equatable.dart';

/// Where a chant book on the Chants page comes from; decides which screen
/// opens it.
enum ChantBookSource {
  /// The user's own or imported collection (`/users/me/recitation-collections`).
  personal,

  /// A space's collection, from the practices feed.
  space,
}

/// One chant book card on the Chants page, whichever API it came from.
class ChantBook extends Equatable {
  const ChantBook({
    required this.id,
    required this.name,
    required this.source,
    this.imageUrl,
    this.chantCount = 0,
    this.audioItemCount = 0,
    this.subtitle,
    this.groupId,
    this.groupAvatarUrl,
    this.isJoinedSpace = false,
    this.isVerifiedSpace = false,
    this.isDraft = false,
  });

  final String id;
  final String name;
  final ChantBookSource source;
  final String? imageUrl;
  final int chantCount;

  /// 0 until the backend sends `audio_item_count` (Q2).
  final int audioItemCount;

  /// Space name, or the owner of an imported book; null for the user's own.
  final String? subtitle;
  final String? groupId;
  final String? groupAvatarUrl;
  final bool isJoinedSpace;

  /// The space in [subtitle] is verified by WeBuddhist: the blue tick.
  final bool isVerifiedSpace;

  /// A space book still in draft, which only the space's editors see.
  final bool isDraft;

  bool get hasAudio => audioItemCount > 0;

  @override
  List<Object?> get props => [
    id,
    name,
    source,
    imageUrl,
    chantCount,
    audioItemCount,
    subtitle,
    groupId,
    groupAvatarUrl,
    isJoinedSpace,
    isVerifiedSpace,
    isDraft,
  ];
}

/// One page of the user's chant books.
class ChantBooksPage extends Equatable {
  const ChantBooksPage({
    required this.books,
    required this.skip,
    required this.total,
  });

  static const empty = ChantBooksPage(books: [], skip: 0, total: 0);

  final List<ChantBook> books;
  final int skip;
  final int total;

  bool get hasMore => skip + books.length < total;

  @override
  List<Object?> get props => [books, skip, total];
}

/// Space chant books split into the user's spaces and everyone else's.
class SpaceChantBooks extends Equatable {
  const SpaceChantBooks({
    this.yours = const [],
    this.others = const [],
    this.isPartial = false,
  });

  static const empty = SpaceChantBooks();

  final List<ChantBook> yours;
  final List<ChantBook> others;

  /// True when a later page of the feed failed, so books are missing from
  /// both lists; the page says so and offers a retry.
  final bool isPartial;

  /// The design's "new user" layout applies when the user's spaces have no
  /// chant books: no Your / Other split, no toggle.
  bool get hasYourSpaces => yours.isNotEmpty;

  /// Every book, the user's spaces first.
  List<ChantBook> get all => [...yours, ...others];

  /// [drafts] (books only their space's editors see) at the front of
  /// [yours], each book once.
  SpaceChantBooks withDraftsFirst(List<ChantBook> drafts) {
    if (drafts.isEmpty) return this;
    final ids = {for (final book in drafts) book.id};
    return SpaceChantBooks(
      yours: [...drafts, ...yours.where((book) => !ids.contains(book.id))],
      others: [...others.where((book) => !ids.contains(book.id))],
      isPartial: isPartial,
    );
  }

  @override
  List<Object?> get props => [yours, others, isPartial];
}
