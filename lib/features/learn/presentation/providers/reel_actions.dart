import 'dart:async';

import 'package:flutter_pecha/core/analytics/share_analytics.dart';
import 'package:flutter_pecha/core/services/share_count/share_counts_provider.dart';
import 'package:flutter_pecha/core/utils/app_logger.dart';
import 'package:flutter_pecha/features/connect/presentation/providers/connect_providers.dart';
import 'package:flutter_pecha/features/learn/data/datasource/reels_remote_datasource.dart';
import 'package:flutter_pecha/features/learn/domain/entities/reel.dart';
import 'package:flutter_pecha/features/learn/presentation/providers/reels_providers.dart';
import 'package:flutter_pecha/features/learn/presentation/providers/space_reels_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The viewer's actions on a reel. Each one shows its result at once in every
/// feed holding the reel, then rolls back if the server refuses. Callers ask
/// guests to sign in first; these assume a signed-in user.
class ReelActions {
  ReelActions(this._ref);

  final Ref _ref;
  final _logger = AppLogger('ReelActions');

  /// Reels with a like or save request on its way; taps wait for it.
  final _pendingLike = <String>{};
  final _pendingSave = <String>{};

  /// A like or save request for [reelId] is on its way, so a tap now is
  /// ignored (and must not be counted as one).
  bool likePending(String reelId) => _pendingLike.contains(reelId);
  bool savePending(String reelId) => _pendingSave.contains(reelId);

  ReelsRemoteDatasource get _remote => _ref.read(reelsRemoteDatasourceProvider);

  Iterable<ReelFeedNotifier> get _feeds => [
    for (final tab in ReelFeedTab.values)
      _ref.read(reelFeedProvider(tab).notifier),
  ];

  /// Space reel lists open now (a profile's Learn tab and its viewer).
  final _spaceLists = <SpaceReelsNotifier>{};

  void attach(SpaceReelsNotifier list) => _spaceLists.add(list);
  void detach(SpaceReelsNotifier list) => _spaceLists.remove(list);

  void _updateEverywhere(String reelId, Reel Function(Reel) update) {
    for (final feed in _feeds) {
      feed.updateReel(reelId, update);
    }
    for (final list in [..._spaceLists]) {
      if (list.mounted) list.updateReel(reelId, update);
    }
  }

  /// Likes or unlikes; returns false when the server refused, and puts back
  /// only the like state and count. A tap while a request is out is ignored,
  /// so nothing else can change those two meanwhile.
  Future<bool> toggleLike(Reel reel) async {
    if (!_pendingLike.add(reel.id)) return true;
    final wasLiked = reel.viewer.liked;
    final likesBefore = reel.counts.likes;
    final liked = !wasLiked;
    _updateEverywhere(
      reel.id,
      (r) => r.copyWith(
        viewer: r.viewer.copyWith(liked: liked),
        counts: r.counts.copyWith(
          likes: (likesBefore + (liked ? 1 : -1)).clamp(0, 1 << 31),
        ),
      ),
    );
    try {
      liked ? await _remote.like(reel.id) : await _remote.unlike(reel.id);
      return true;
    } catch (e) {
      _logger.error('Failed to ${liked ? 'like' : 'unlike'} ${reel.id}', e);
      _updateEverywhere(
        reel.id,
        (r) => r.copyWith(
          viewer: r.viewer.copyWith(liked: wasLiked),
          counts: r.counts.copyWith(likes: likesBefore),
        ),
      );
      return false;
    } finally {
      _pendingLike.remove(reel.id);
    }
  }

  /// Double-tap: only ever likes. False when the server refused.
  Future<bool> like(Reel reel) async {
    if (reel.viewer.liked) return true;
    return toggleLike(reel);
  }

  Future<bool> toggleSave(Reel reel) async {
    if (!_pendingSave.add(reel.id)) return true;
    final wasSaved = reel.viewer.saved;
    final saved = !wasSaved;
    _updateEverywhere(
      reel.id,
      (r) => r.copyWith(viewer: r.viewer.copyWith(saved: saved)),
    );
    try {
      saved ? await _remote.save(reel.id) : await _remote.unsave(reel.id);
      return true;
    } catch (e) {
      _logger.error('Failed to ${saved ? 'save' : 'unsave'} ${reel.id}', e);
      // Only the save flag: a like that landed meanwhile stays.
      _updateEverywhere(
        reel.id,
        (r) => r.copyWith(viewer: r.viewer.copyWith(saved: wasSaved)),
      );
      return false;
    } finally {
      _pendingSave.remove(reel.id);
    }
  }

  /// Joins the reel's space; Following then includes its reels.
  Future<bool> joinSpace(ReelSpace space) async {
    void mark(bool joined) {
      for (final feed in _feeds) {
        feed.updateSpace(space.id, (s) => s.copyWith(isFollowing: joined));
      }
      for (final list in [..._spaceLists]) {
        if (list.mounted) {
          list.updateSpace(space.id, (s) => s.copyWith(isFollowing: joined));
        }
      }
    }

    mark(true);
    try {
      await _remote.joinSpace(space.id);
      _ref.invalidate(myGroupsProvider);
      // Following now has this space's reels; reload it if it was loaded.
      const following = ReelFeedTab.following;
      if (_ref.read(reelFeedProvider(following)).hasLoaded) {
        await _ref.read(reelFeedProvider(following).notifier).refresh();
      }
      return true;
    } catch (e) {
      _logger.error('Failed to join ${space.id}', e);
      mark(false);
      return false;
    }
  }

  /// Hides the reel from both feeds. Returns an undo, or null if the server
  /// refused (the reel is put back).
  Future<Future<void> Function()?> markNotInterested(Reel reel) async {
    final removed = <ReelFeedNotifier, int>{};
    for (final feed in _feeds) {
      final index = feed.removeReel(reel.id);
      if (index >= 0) removed[feed] = index;
    }
    // A space's own grid and viewer drop it too, as the feeds do.
    final removedFromSpaces = <SpaceReelsNotifier, int>{};
    for (final list in [..._spaceLists]) {
      final index = list.mounted ? list.removeReel(reel.id) : -1;
      if (index >= 0) removedFromSpaces[list] = index;
    }
    void putBack() {
      removed.forEach((feed, i) => feed.restoreReel(reel, i));
      removedFromSpaces.forEach((list, i) {
        if (list.mounted) list.restoreReel(reel, i);
      });
    }
    try {
      await _remote.markNotInterested(reel.id);
    } catch (e) {
      _logger.error('Failed to mark ${reel.id} not interested', e);
      putBack();
      return null;
    }
    return () async {
      putBack();
      try {
        await _remote.undoNotInterested(reel.id);
      } catch (e) {
        _logger.error('Failed to undo not interested on ${reel.id}', e);
      }
    };
  }

  Future<bool> report(Reel reel, {required String reason, String? note}) async {
    try {
      await _remote.report(reel.id, reason: reason, note: note);
      return true;
    } catch (e) {
      _logger.error('Failed to report ${reel.id}', e);
      return false;
    }
  }

  /// The share sheet was used, not dismissed: counts it the way a post's
  /// share is counted (`POST /share/track`, the counter `counts.shares` and
  /// the ranking read). [channel] is the app the share sheet reported.
  void recordShare(Reel reel, {String? channel}) {
    unawaited(
      _ref
          .read(shareCountsProvider.notifier)
          .recordShare(
            ShareSurface.post,
            reel.id,
            base: reel.counts.shares,
            format: 'link',
            channel: channel,
          ),
    );
  }

  /// Puts a post's share count, as [shareCountsProvider] learns it, on the
  /// rail of the same reel: at once when shared, then the server's own.
  void _onShareCounts(
    Map<ShareCountKey, int>? previous,
    Map<ShareCountKey, int> next,
  ) {
    for (final MapEntry(:key, value: count) in next.entries) {
      final (surface, reelId) = key;
      if (surface != ShareSurface.post || previous?[key] == count) continue;
      _updateEverywhere(
        reelId,
        (r) =>
            r.counts.shares == count
                ? r
                : r.copyWith(counts: r.counts.copyWith(shares: count)),
      );
    }
  }

  /// Keeps the comment count on the rail in step with the comments sheet.
  void setCommentCount(String reelId, int count) {
    _updateEverywhere(
      reelId,
      (r) => r.copyWith(counts: r.counts.copyWith(comments: count)),
    );
  }
}

final reelActionsProvider = Provider<ReelActions>((ref) {
  final actions = ReelActions(ref);
  ref.listen(shareCountsProvider, actions._onShareCounts);
  return actions;
});
