import 'package:flutter_pecha/features/learn/domain/entities/reel.dart';

/// Parses the backend's `ReelDTO` (RFC #1313, section 4.5). Unknown, missing
/// or wrongly typed fields fall back to safe defaults; a reel whose type isn't known,
/// or that has nothing to show yet, parses to null and is skipped.
class ReelModel {
  ReelModel._();

  static Reel? fromJson(Map<String, dynamic> json) {
    final id = _nonEmpty(json['id']);
    final type = ReelType.tryParse(json['type']);
    if (id == null || type == null) return null;

    final video = _video(json['video']);
    final images = _images(json['images']);
    if (type == ReelType.video && video == null) return null;
    if (type == ReelType.carousel && images.isEmpty) return null;

    final space = json['space'];
    final spaceJson = space is Map<String, dynamic> ? space : const {};
    final counts = json['counts'];
    final countsJson = counts is Map<String, dynamic> ? counts : const {};
    final viewer = json['viewer'];
    final viewerJson = viewer is Map<String, dynamic> ? viewer : const {};

    return Reel(
      id: id,
      type: type,
      space: ReelSpace(
        id: _str(spaceJson['id']),
        name: _str(spaceJson['name']),
        avatarUrl: _nonEmpty(spaceJson['avatar_url']),
        isFollowing: spaceJson['is_following'] == true,
        isVerified: spaceJson['is_verified'] == true,
      ),
      caption: _str(json['caption']),
      language: (_str(json['language'])).toUpperCase(),
      publishedAt: DateTime.tryParse(_str(json['published_at'])),
      video: video,
      images: images,
      fullTeaching: _fullTeaching(json['full_teaching']),
      counts: ReelCounts(
        likes: _int(countsJson['likes']),
        comments: _int(countsJson['comments']),
        shares: _int(countsJson['shares']),
        views: _intOrNull(countsJson['views']),
      ),
      viewer: ReelViewer(
        liked: viewerJson['liked'] == true,
        saved: viewerJson['saved'] == true,
      ),
    );
  }

  /// `{ "reels": [...], "next_cursor": "…" | null }`
  static ReelFeedPage pageFromJson(Map<String, dynamic> json) {
    final list = json['reels'];
    return ReelFeedPage(
      reels: [
        if (list is List)
          for (final item in list.whereType<Map<String, dynamic>>())
            if (_tryParse(item) case final reel?) reel,
      ],
      nextCursor: _nonEmpty(json['next_cursor']),
    );
  }

  /// `{ "reels": [...], "skip": 0, "limit": 20, "total": 42 }`
  ///
  /// Paging goes by the [skip] and [limit] that were asked for, not the
  /// server's echo of them.
  static ReelListPage listPageFromJson(
    Map<String, dynamic> json, {
    required int skip,
    required int limit,
  }) {
    final list = json['reels'];
    final items =
        list is List
            ? list.whereType<Map<String, dynamic>>().toList()
            : const <Map<String, dynamic>>[];
    return ReelListPage(
      reels: [
        for (final item in items)
          if (_tryParse(item) case final reel?) reel,
      ],
      skip: skip,
      limit: limit,
      received: items.length,
      total: _intOrNull(json['total']),
    );
  }

  static ReelVideo? _video(Object? value) {
    if (value is! Map<String, dynamic>) return null;
    final hls = _nonEmpty(value['hls_url']);
    final mp4 = _nonEmpty(value['mp4_url']);
    if (hls == null && mp4 == null) return null;
    return ReelVideo(
      hlsUrl: hls,
      mp4Url: mp4,
      duration: Duration(milliseconds: _int(value['duration_ms'])),
      width: _intOrNull(value['width']),
      height: _intOrNull(value['height']),
      coverUrl: _nonEmpty(value['cover_url']),
    );
  }

  static List<ReelImage> _images(Object? value) {
    if (value is! List) return const [];
    return [
      for (final image in value.whereType<Map<String, dynamic>>())
        if (_nonEmpty(image['url']) case final url?)
          ReelImage(
            url: url,
            thumbnailUrl: _nonEmpty(image['thumbnail_url']),
            width: _intOrNull(image['width']),
            height: _intOrNull(image['height']),
            altText: _nonEmpty(image['alt_text']),
          ),
    ];
  }

  static ReelFullTeaching? _fullTeaching(Object? value) {
    if (value is! Map<String, dynamic>) return null;
    final type = ReelFullTeachingType.tryParse(value['type']);
    final title = _nonEmpty(value['title']);
    if (type == null || title == null) return null;
    final url = _nonEmpty(value['url']);
    final targetId = _nonEmpty(value['target_id']);
    if (type == ReelFullTeachingType.url && url == null) return null;
    if (type != ReelFullTeachingType.url && targetId == null) return null;
    return ReelFullTeaching(
      type: type,
      title: title,
      url: url,
      targetId: targetId,
    );
  }

  /// One malformed reel is skipped instead of failing the whole page.
  static Reel? _tryParse(Map<String, dynamic> json) {
    try {
      return fromJson(json);
    } catch (_) {
      return null;
    }
  }

  static int _int(Object? value) => _intOrNull(value) ?? 0;

  static int? _intOrNull(Object? value) => value is num ? value.toInt() : null;

  static String _str(Object? value) => value is String ? value : '';

  static String? _nonEmpty(Object? value) =>
      value is String && value.trim().isNotEmpty ? value : null;
}
