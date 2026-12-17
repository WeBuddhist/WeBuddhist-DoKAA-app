/// A reel: one short vertical video or a carousel of 1–10 images that a space
/// published to the Learn tab. The backend serves it as a post with
/// `format: REEL` (WeBuddhist-Backend RFC #1313, `ReelDTO`).
class Reel {
  const Reel({
    required this.id,
    required this.type,
    required this.space,
    required this.caption,
    required this.language,
    this.publishedAt,
    this.video,
    this.images = const [],
    this.fullTeaching,
    required this.counts,
    required this.viewer,
  });

  final String id;
  final ReelType type;
  final ReelSpace space;

  /// The description; reels have no title. Already in the reader's language
  /// when the server translated it.
  final String caption;

  /// Upper-case language code the reel was published in (`EN`, `BO`, …).
  final String language;
  final DateTime? publishedAt;

  /// Set for [ReelType.video]; null until processing finishes.
  final ReelVideo? video;

  /// Set for [ReelType.carousel], in display order.
  final List<ReelImage> images;
  final ReelFullTeaching? fullTeaching;
  final ReelCounts counts;
  final ReelViewer viewer;

  bool get isVideo => type == ReelType.video;

  Reel copyWith({ReelSpace? space, ReelCounts? counts, ReelViewer? viewer}) {
    return Reel(
      id: id,
      type: type,
      space: space ?? this.space,
      caption: caption,
      language: language,
      publishedAt: publishedAt,
      video: video,
      images: images,
      fullTeaching: fullTeaching,
      counts: counts ?? this.counts,
      viewer: viewer ?? this.viewer,
    );
  }
}

enum ReelType {
  video,
  carousel;

  static ReelType? tryParse(Object? value) => switch (value) {
    'video' => ReelType.video,
    'carousel' => ReelType.carousel,
    _ => null,
  };
}

/// The space that published a reel.
class ReelSpace {
  const ReelSpace({
    required this.id,
    required this.name,
    this.avatarUrl,
    this.isFollowing = false,
    this.isVerified = false,
  });

  final String id;
  final String name;
  final String? avatarUrl;

  /// Verified by WeBuddhist: shows the blue tick by its name.
  final bool isVerified;

  /// The viewer has joined the space. Always false for guests.
  final bool isFollowing;

  ReelSpace copyWith({bool? isFollowing}) => ReelSpace(
    id: id,
    name: name,
    avatarUrl: avatarUrl,
    isFollowing: isFollowing ?? this.isFollowing,
    isVerified: isVerified,
  );
}

class ReelVideo {
  const ReelVideo({
    this.hlsUrl,
    this.mp4Url,
    required this.duration,
    this.width,
    this.height,
    this.coverUrl,
  });

  /// HLS master playlist; preferred for playback.
  final String? hlsUrl;

  /// Progressive 1080p MP4, the fallback when HLS fails.
  final String? mp4Url;
  final Duration duration;
  final int? width;
  final int? height;
  final String? coverUrl;
}

class ReelImage {
  const ReelImage({
    required this.url,
    this.thumbnailUrl,
    this.width,
    this.height,
    this.altText,
  });

  final String url;
  final String? thumbnailUrl;
  final int? width;
  final int? height;

  /// Read out by screen readers.
  final String? altText;

  /// Width over height; the first image's ratio sets the carousel's shape.
  double? get aspectRatio {
    final w = width;
    final h = height;
    return (w != null && h != null && h > 0) ? w / h : null;
  }
}

/// The optional link to the full teaching a reel was cut from.
class ReelFullTeaching {
  const ReelFullTeaching({
    required this.type,
    required this.title,
    this.url,
    this.targetId,
  });

  final ReelFullTeachingType type;
  final String title;

  /// Set when [type] is [ReelFullTeachingType.url].
  final String? url;

  /// The plan or text id when [type] is plan or text.
  final String? targetId;
}

enum ReelFullTeachingType {
  url,
  plan,
  text;

  static ReelFullTeachingType? tryParse(Object? value) => switch (value) {
    'url' => ReelFullTeachingType.url,
    'plan' => ReelFullTeachingType.plan,
    'text' => ReelFullTeachingType.text,
    _ => null,
  };
}

class ReelCounts {
  const ReelCounts({
    this.likes = 0,
    this.comments = 0,
    this.shares = 0,
    this.views,
  });

  final int likes;
  final int comments;
  final int shares;

  /// Times the reel was watched. Null where the server doesn't send it (so
  /// far only a space admin's `view=manage` lists carry it).
  final int? views;

  ReelCounts copyWith({int? likes, int? comments, int? shares}) => ReelCounts(
    likes: likes ?? this.likes,
    comments: comments ?? this.comments,
    shares: shares ?? this.shares,
    views: views,
  );
}

/// The viewer's own state on a reel; both false for guests.
class ReelViewer {
  const ReelViewer({this.liked = false, this.saved = false});

  final bool liked;
  final bool saved;

  ReelViewer copyWith({bool? liked, bool? saved}) =>
      ReelViewer(liked: liked ?? this.liked, saved: saved ?? this.saved);
}

/// One page of `GET /feed/reels`.
class ReelFeedPage {
  const ReelFeedPage({required this.reels, this.nextCursor});

  final List<Reel> reels;

  /// Null once there's nothing more.
  final String? nextCursor;
}

/// One page of `GET /posts?format=REEL&space_id=…` (skip/limit paging).
class ReelListPage {
  const ReelListPage({
    required this.reels,
    required this.skip,
    required this.limit,
    required this.received,
    this.total,
  });

  final List<Reel> reels;

  /// The skip and limit this page was asked for (not the server's echo, so
  /// a reply without them still pages on).
  final int skip;
  final int limit;

  /// Reels the server sent, counting any the parser skipped, so the next
  /// page starts after them.
  final int received;

  /// All of the space's reels; null when the server doesn't say.
  final int? total;

  int get nextSkip => skip + received;

  /// Without a total, a full page means there may be more.
  bool get hasMore {
    if (received == 0) return false;
    final total = this.total;
    return total != null ? nextSkip < total : received >= limit;
  }
}

/// The two Learn feeds.
enum ReelFeedTab {
  /// Ranked reels from all public spaces plus the user's own; guests read it.
  forYou('for_you'),

  /// Newest reels from spaces the user joined. Needs sign-in.
  following('following');

  const ReelFeedTab(this.apiValue);
  final String apiValue;
}

/// A view event for `POST /posts/events`, batched by the feed.
class ReelEvent {
  const ReelEvent({
    required this.postId,
    required this.type,
    required this.occurredAt,
    this.watchMs,
  });

  final String postId;
  final ReelEventType type;
  final DateTime occurredAt;

  /// Only for [ReelEventType.watchTime].
  final int? watchMs;

  Map<String, dynamic> toJson() => {
    'post_id': postId,
    'type': type.apiValue,
    'occurred_at': occurredAt.toUtc().toIso8601String(),
    if (watchMs != null) 'watch_ms': watchMs,
  };
}

enum ReelEventType {
  /// The reel became the visible one.
  viewStarted('view_started'),

  /// 3 s watched, or a carousel's second slide reached.
  engagedView('engaged_view'),

  /// Sent when leaving a reel, with the time watched.
  watchTime('watch_time'),

  /// The video played to the end, or the last slide was reached.
  completed('completed'),
  fullTeachingTap('full_teaching_tap');

  const ReelEventType(this.apiValue);
  final String apiValue;
}
