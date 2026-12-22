import 'package:flutter/material.dart';
import 'package:flutter_pecha/core/analytics/share_analytics.dart';
import 'package:flutter_pecha/core/constants/app_assets.dart';
import 'package:flutter_pecha/core/constants/app_config.dart';
import 'package:flutter_pecha/core/error/failures.dart';
import 'package:flutter_pecha/core/extensions/context_ext.dart';
import 'package:flutter_pecha/core/services/share_count/share_counts_provider.dart';
import 'package:flutter_pecha/core/theme/app_colors.dart';
import 'package:flutter_pecha/core/theme/font_config.dart';
import 'package:flutter_pecha/core/widgets/verified_tick.dart';
import 'package:flutter_pecha/core/widgets/cached_network_image_widget.dart';
import 'package:flutter_pecha/core/widgets/error_state_widget.dart';
import 'package:flutter_pecha/features/auth/presentation/providers/state_providers.dart';
import 'package:flutter_pecha/features/auth/presentation/widgets/login_drawer.dart';
import 'package:flutter_pecha/features/connect/domain/entities/connect_post.dart';
import 'package:flutter_pecha/features/connect/domain/entities/connect_post_comment.dart';
import 'package:flutter_pecha/features/connect/presentation/providers/connect_post_comments_providers.dart';
import 'package:flutter_pecha/features/connect/presentation/providers/connect_post_detail_provider.dart';
import 'package:flutter_pecha/features/connect/presentation/providers/connect_signal_providers.dart';
import 'package:flutter_pecha/features/connect/presentation/providers/connect_post_like_actions.dart';
import 'package:flutter_pecha/features/connect/presentation/utils/connect_like_utils.dart';
import 'package:flutter_pecha/features/connect/presentation/utils/connect_post_share.dart';
import 'package:flutter_pecha/features/connect/presentation/widgets/connect_post_comment_tile.dart';
import 'package:flutter_pecha/features/connect/presentation/widgets/connect_comment_composer.dart';
import 'package:flutter_pecha/features/connect/presentation/widgets/connect_post_likers_sheet.dart';
import 'package:flutter_pecha/features/connect/presentation/widgets/connect_post_media_grid.dart';
import 'package:flutter_pecha/features/connect/presentation/widgets/connect_post_media_viewer.dart';
import 'package:flutter_pecha/features/connect/presentation/widgets/connect_comments_skeleton.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter_pecha/core/utils/network_image_utils.dart';
import 'package:flutter_pecha/features/auth/presentation/widgets/guest_name_sheet.dart';

bool _containsTibetan(String value) {
  return RegExp(r'[\u0F00-\u0FFF]').hasMatch(value);
}

class ConnectPostDetailScreen extends ConsumerWidget {
  const ConnectPostDetailScreen({
    super.key,
    required this.postId,
    this.initialPost,
    this.includeUnfollowed = false,
  });

  final String postId;
  final ConnectPost? initialPost;
  final bool includeUnfollowed;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return Scaffold(
      resizeToAvoidBottomInset: false,
      backgroundColor:
          isDark ? AppColors.scaffoldBackgroundDark : AppColors.surfaceLight,
      body: SafeArea(
        bottom: false,
        child: ConnectPostDetailPanel(
          postId: postId,
          initialPost: initialPost,
          includeUnfollowed: includeUnfollowed,
          showTopBar: true,
        ),
      ),
    );
  }
}

class ConnectPostDetailPanel extends ConsumerStatefulWidget {
  const ConnectPostDetailPanel({
    super.key,
    required this.postId,
    this.initialPost,
    this.includeUnfollowed = false,
    this.groupId,
    this.scrollController,
    this.showTopBar = false,
    this.showPostPreview = true,
  });

  final String postId;
  final ConnectPost? initialPost;
  final bool includeUnfollowed;
  final String? groupId;
  final ScrollController? scrollController;
  final bool showTopBar;
  final bool showPostPreview;

  @override
  ConsumerState<ConnectPostDetailPanel> createState() =>
      _ConnectPostDetailPanelState();
}

class _ConnectPostDetailPanelState
    extends ConsumerState<ConnectPostDetailPanel> {
  late final ScrollController _scrollController;
  late final bool _ownsScrollController;
  late ConnectPost _post;

  /// False while a panel opened with only an id (a push) has not loaded its
  /// post yet; the post card is not shown until it has.
  late bool _hasPost;
  final ConnectOptimisticLikeState _likeState = ConnectOptimisticLikeState();

  /// Count the likes and the comments made here, each on its own, so a
  /// reload can tell which of them landed while its request was on the way.
  int _likeChanges = 0;
  int _commentChanges = 0;
  int? _likeChangesAtLoadStart;
  int? _commentChangesAtLoadStart;
  ConnectPostComment? _replyTarget;
  final TextEditingController _commentController = TextEditingController();
  final FocusNode _commentFocusNode = FocusNode();

  @override
  void initState() {
    super.initState();
    _post = widget.initialPost ?? _emptyPost(widget.postId);
    _hasPost = widget.initialPost != null;
    if (!_hasPost) {
      // listenManual: a provider cannot be listened to with ref.listen
      // outside build. The subscription closes itself when the State is
      // disposed, and keeps the autoDispose provider alive until then.
      ref.listenManual(connectPostDetailProvider(widget.postId), (_, next) {
        // A reload keeps the previous post as its value while it runs; that
        // is not a new answer, only the moment to note where we stood.
        if (next.isLoading) {
          _likeChangesAtLoadStart ??= _likeChanges;
          _commentChangesAtLoadStart ??= _commentChanges;
          return;
        }
        // A failed reload still carries the previous post as its value; it
        // is older than what is on screen, so keep ours.
        if (next.hasError) {
          _likeChangesAtLoadStart = null;
          _commentChangesAtLoadStart = null;
          return;
        }
        final loaded = next.valueOrNull;
        if (loaded != null) _applyLoadedPost(loaded);
      }, fireImmediately: true);
    }
    _ownsScrollController = widget.scrollController == null;
    _scrollController = widget.scrollController ?? ScrollController();
    _scrollController.addListener(_onScroll);
  }

  @override
  void dispose() {
    _scrollController.removeListener(_onScroll);
    if (_ownsScrollController) {
      _scrollController.dispose();
    }
    _commentController.dispose();
    _commentFocusNode.dispose();
    super.dispose();
  }

  ConnectPost _emptyPost(String postId) {
    return ConnectPost(
      id: postId,
      groupId: '',
      caption: '',
      status: '',
      creatorName: '',
    );
  }

  /// Takes the post loaded by id, also after a reload (language, sign-in).
  void _applyLoadedPost(ConnectPost loaded) {
    if (!mounted) return;
    // The request left before a like or comment made here was saved, so
    // that one count is older than what is on screen: keep ours. The other
    // comes from the answer (a sign-in brings the reader's own like state).
    final likedSinceLoadStart =
        _likeChangesAtLoadStart != null &&
        _likeChangesAtLoadStart != _likeChanges;
    final commentedSinceLoadStart =
        _commentChangesAtLoadStart != null &&
        _commentChangesAtLoadStart != _commentChanges;
    _likeChangesAtLoadStart = null;
    _commentChangesAtLoadStart = null;
    setState(() {
      _post = loaded.copyWith(
        likedByMe: likedSinceLoadStart ? _post.likedByMe : null,
        likeCount: likedSinceLoadStart ? _post.likeCount : null,
        commentCount: commentedSinceLoadStart ? _post.commentCount : null,
      );
      _hasPost = true;
      // A like still being sent keeps its optimistic look until it lands.
      if (!likedSinceLoadStart && !_likeState.isSubmitting) {
        _likeState.clearOverrides();
      }
    });
  }

  bool get _isLiked => _likeState.isLiked(_post.likedByMe);

  int get _likeCount => _likeState.likeCount(
    serverLikeCount: _post.likeCount,
    serverLikedByMe: _post.likedByMe,
  );

  void _onScroll() {
    if (_scrollController.position.pixels >=
        _scrollController.position.maxScrollExtent - 200) {
      ref.read(connectPostCommentsProvider(widget.postId).notifier).loadMore();
    }
  }

  void _startReply(ConnectPostComment comment) {
    final authState = ref.read(authProvider);
    if (authState.isGuest || !authState.isLoggedIn) {
      LoginDrawer.show(context, ref, feature: 'post_comment_reply');
      return;
    }

    setState(() {
      _replyTarget = comment;
      _commentController.text = '@${comment.user.mentionHandle} ';
      _commentController.selection = TextSelection.collapsed(
        offset: _commentController.text.length,
      );
    });
    _commentFocusNode.requestFocus();
  }

  void _clearReply() {
    setState(() => _replyTarget = null);
  }

  Future<void> _submitComment() async {
    final authState = ref.read(authProvider);
    if (authState.isGuest || !authState.isLoggedIn) {
      LoginDrawer.show(context, ref, feature: 'post_comment');
      return;
    }

    final text = _commentController.text.trim();
    if (text.isEmpty) return;
    if (!await ensureGuestNamed(context, ref) || !mounted) return;

    final success = await ref
        .read(connectPostCommentsProvider(widget.postId).notifier)
        .submitComment(text: text, parentCommentId: _replyTarget?.id);

    if (!mounted || !success) return;

    _commentController.clear();
    _clearReply();
    _updatePostCommentCount(_post.commentCount + 1);
    _commentFocusNode.unfocus();
  }

  void _updatePostCommentCount(int count) {
    setState(() {
      _commentChanges++;
      _post = _post.copyWith(commentCount: count);
    });
    ref
        .read(connectPostLikeActionsProvider)
        .syncPost(
          _post,
          includeUnfollowed: widget.includeUnfollowed,
          groupId: widget.groupId,
        );
  }

  void _openMediaViewer(List<ConnectPostMedia> media, int index) {
    ConnectPostMediaViewer.show(
      context,
      media: media,
      initialIndex: index,
      title: _post.groupName,
      actions: ConnectPostMediaViewerActions(
        post: _post.copyWith(likedByMe: _isLiked, likeCount: _likeCount),
        includeUnfollowed: widget.includeUnfollowed,
        groupId: widget.groupId,
        onLikeChanged: _onViewerLikeChanged,
        // The comments are already on this screen; jump to the input.
        onComment: () {
          if (mounted) _commentFocusNode.requestFocus();
        },
      ),
    );
  }

  void _onViewerLikeChanged(ConnectPost updated) {
    if (!mounted) return;
    setState(() {
      _likeChanges++;
      _likeState.clearOverrides();
      _post = _post.copyWith(
        likedByMe: updated.likedByMe,
        likeCount: updated.likeCount,
      );
    });
  }

  Future<void> _toggleLike() async {
    if (_likeState.isSubmitting ||
        ref.read(connectPostLikeActionsProvider).pendingLike(_post.id) !=
            null) {
      return;
    }

    final authState = ref.read(authProvider);
    if (authState.isGuest || !authState.isLoggedIn) {
      LoginDrawer.show(context, ref, feature: 'post_like');
      return;
    }

    final wasLiked = _isLiked;
    setState(() => _likeState.beginToggle(wasLiked));

    final result = await ref
        .read(connectPostLikeActionsProvider)
        .toggleLike(
          post: _post,
          wasLiked: wasLiked,
          optimisticLikeCount: _likeCount,
          includeUnfollowed: widget.includeUnfollowed,
          groupId: widget.groupId,
          surface: 'detail',
        );

    if (!mounted) return;

    if (!result.isSuccess) {
      setState(() => _likeState.revert(wasLiked));
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            wasLiked
                ? context.l10n.connect_failed_unlike_post_error
                : context.l10n.connect_failed_like_post_error,
          ),
        ),
      );
      return;
    }

    setState(() {
      _likeChanges++;
      _likeState.commitSuccess(
        serverLikeCount: _post.likeCount,
        serverLikedByMe: _post.likedByMe,
      );
      _post = result.updatedPost!;
    });
  }

  Future<void> _sharePost() => shareConnectPost(context, ref, _post);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final commentsState = ref.watch(connectPostCommentsProvider(widget.postId));
    // New comments refetch the list; the path needs the post's group.
    final signalGroupId =
        (widget.groupId ?? '').isNotEmpty ? widget.groupId! : _post.groupId;
    if (signalGroupId.isNotEmpty) {
      ref.watch(
        postCommentsSignalProvider((
          groupId: signalGroupId,
          postId: widget.postId,
        )),
      );
    }
    final isSubmittingComment = ref.watch(
      connectPostCommentsProvider(
        widget.postId,
      ).select((state) => state.isSubmitting),
    );
    final commentCount =
        commentsState.total > 0 ? commentsState.total : _post.commentCount;
    // Only watched while the post is missing; once shown, a failed reload
    // must not replace it. A retry in flight shows the skeleton again.
    final postLoad =
        _hasPost ? null : ref.watch(connectPostDetailProvider(widget.postId));
    final postLoadError =
        postLoad == null || postLoad.isLoading ? null : postLoad.error;

    return Column(
      children: [
        if (widget.showTopBar) _buildTopBar(context),
        Expanded(
          child: MediaQuery.removeViewInsets(
            context: context,
            removeBottom: true,
            child:
                !_hasPost
                    ? _buildPostLoading(context, isDark, postLoadError)
                    : _buildBody(context, isDark, commentsState, commentCount),
          ),
        ),
        // Nothing to comment on until the post is there.
        if (_hasPost)
          ConnectCommentComposer(
            controller: _commentController,
            focusNode: _commentFocusNode,
            isSubmitting: isSubmittingComment,
            onSubmit: _submitComment,
            replyHandle: _replyTarget?.user.mentionHandle,
            onClearReply: _clearReply,
          ),
      ],
    );
  }

  Widget _buildTopBar(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 4, 8, 0),
      child: Row(
        children: [
          const Spacer(),
          IconButton(
            icon: const Icon(AppAssets.x),
            onPressed: () {
              if (context.canPop()) {
                context.pop();
              }
            },
          ),
        ],
      ),
    );
  }

  /// Shown instead of the body while the post itself is being loaded by id.
  Widget _buildPostLoading(BuildContext context, bool isDark, Object? error) {
    if (error == null) {
      return const ConnectCommentsSkeleton();
    }

    if (error is NotFoundFailure) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            context.l10n.connect_post_unavailable,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 15,
              color:
                  isDark ? AppColors.textTertiaryDark : AppColors.textSecondary,
            ),
          ),
        ),
      );
    }

    return ErrorStateWidget(
      error: error,
      onRetry: () => ref.invalidate(connectPostDetailProvider(widget.postId)),
    );
  }

  Widget _buildBody(
    BuildContext context,
    bool isDark,
    ConnectPostCommentsState commentsState,
    int commentCount,
  ) {
    if (commentsState.isLoading && commentsState.comments.isEmpty) {
      return ConnectCommentsSkeleton(
        showPostPreview: widget.showPostPreview,
        postCard:
            widget.showPostPreview
                ? _buildPostCard(context, isDark, commentCount)
                : null,
      );
    }

    if (commentsState.error != null && commentsState.comments.isEmpty) {
      return ErrorStateWidget(
        error: commentsState.error!,
        onRetry:
            () =>
                ref
                    .read(connectPostCommentsProvider(widget.postId).notifier)
                    .retry(),
      );
    }

    final orderedComments = commentsState.orderedComments;

    return ListView(
      controller: _scrollController,
      padding: EdgeInsets.fromLTRB(20, widget.showPostPreview ? 0 : 8, 20, 16),
      children: [
        if (widget.showPostPreview) ...[
          _buildPostCard(context, isDark, commentCount),
          const SizedBox(height: 24),
        ],
        Text(
          context.l10n.connect_post_comments_count(commentCount),
          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 16),
        if (orderedComments.isEmpty && !commentsState.isLoading)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 24),
            child: Text(
              context.l10n.connect_post_comments_empty,
              style: TextStyle(
                fontSize: 15,
                color:
                    isDark
                        ? AppColors.textTertiaryDark
                        : AppColors.textSecondary,
              ),
            ),
          )
        else
          ...orderedComments.map(
            (comment) => ConnectPostCommentTile(
              comment: comment,
              postId: widget.postId,
              onReply: _startReply,
            ),
          ),
        if (commentsState.isLoadingMore)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 16),
            child: Center(child: CircularProgressIndicator()),
          ),
      ],
    );
  }

  Widget _buildPostCard(BuildContext context, bool isDark, int commentCount) {
    final cardColor =
        isDark ? AppColors.cardBackgroundDark : AppColors.surfaceWhite;
    final borderColor = isDark ? AppColors.grey800 : AppColors.grey300;
    final caption = _post.caption.trim();
    final imageMedia =
        _post.media
            .where((item) => item.isImage && item.url.isNotEmpty)
            .toList();
    return Container(
      decoration: BoxDecoration(
        color: cardColor,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: borderColor),
      ),
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _PostAuthorRow(
            name: _post.groupName,
            avatarUrl: _post.groupAvatarUrl,
            isVerified: _post.groupIsVerified,
            isDark: isDark,
          ),
          if (caption.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text(
              caption,
              strutStyle:
                  _containsTibetan(caption)
                      ? AppFontConfig.tibetanStrutStyle(
                        AppConfig.tibetanLanguageCode,
                        15,
                      )
                      : null,
              style: const TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w600,
                height: 1.45,
              ),
            ),
          ],
          if (imageMedia.isNotEmpty) ...[
            const SizedBox(height: 12),
            ConnectPostMediaGrid(
              media: imageMedia,
              isDark: isDark,
              borderRadius: BorderRadius.circular(12),
              onTapImage: (index) => _openMediaViewer(imageMedia, index),
            ),
          ],
          const SizedBox(height: 12),
          Row(
            children: [
              _PostActionButton(
                icon: _isLiked ? AppAssets.heartFill : AppAssets.heart,
                iconColor:
                    _isLiked
                        ? AppColors.error
                        : (isDark
                            ? AppColors.textSecondaryDark
                            : AppColors.textSecondary),
                count: _likeCount,
                isLoading: _likeState.isSubmitting,
                onTap: _toggleLike,
                onCountTap:
                    () => ConnectPostLikersSheet.show(
                      context,
                      ref,
                      postId: _post.id,
                      likeCount: _likeCount,
                    ),
              ),
              const SizedBox(width: 20),
              _PostActionButton(
                icon: AppAssets.chatCircle,
                count: commentCount,
                onTap: () => _commentFocusNode.requestFocus(),
              ),
              const SizedBox(width: 20),
              _PostActionButton(
                icon: AppAssets.share,
                count: watchShareCount(
                  ref,
                  ShareSurface.post,
                  _post.id,
                  base: _post.shareCount,
                ),
                onTap: _sharePost,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _PostAuthorRow extends StatelessWidget {
  const _PostAuthorRow({
    required this.name,
    this.avatarUrl,
    this.isVerified = false,
    required this.isDark,
  });

  final String name;
  final String? avatarUrl;
  final bool isVerified;
  final bool isDark;

  @override
  Widget build(BuildContext context) {
    final displayName =
        name.trim().isNotEmpty
            ? name.trim()
            : context.l10n.connect_group_fallback_title;

    return Row(
      children: [
        CircleAvatar(
          radius: 16,
          backgroundColor:
              isDark ? AppColors.surfaceVariantDark : AppColors.grey100,
          backgroundImage:
              avatarUrl != null && avatarUrl!.isNotEmpty
                  ? avatarUrl!.cachedNetworkImageProvider
                  : null,
          onBackgroundImageError:
              avatarUrl != null && avatarUrl!.isNotEmpty
                  ? reportImageLoadError
                  : null,
          child:
              avatarUrl == null || avatarUrl!.isEmpty
                  ? Icon(
                    AppAssets.profile,
                    size: 16,
                    color:
                        isDark
                            ? AppColors.textTertiaryDark
                            : AppColors.textSecondary,
                  )
                  : null,
        ),
        const SizedBox(width: 10),
        Expanded(
          child: SpaceNameWithTick(
            name: displayName,
            isVerified: isVerified,
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
          ),
        ),
      ],
    );
  }
}

class _PostActionButton extends StatelessWidget {
  const _PostActionButton({
    required this.icon,
    required this.onTap,
    this.iconColor,
    this.count,
    this.isLoading = false,
    this.onCountTap,
  });

  final IconData icon;
  final VoidCallback onTap;
  final Color? iconColor;

  /// Not drawn when null or 0.
  final int? count;
  final bool isLoading;

  /// Gives the count its own tap target beside the icon.
  final VoidCallback? onCountTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final defaultColor =
        isDark ? AppColors.textSecondaryDark : AppColors.textSecondary;

    final radius = BorderRadius.circular(20);
    final iconWidget =
        isLoading
            ? SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: iconColor ?? defaultColor,
              ),
            )
            : Icon(icon, size: 20, color: iconColor ?? defaultColor);
    final label =
        (count ?? 0) <= 0
            ? null
            : Transform.translate(
              offset: const Offset(0, 1),
              child: Text(
                '$count',
                style: TextStyle(
                  color: defaultColor,
                  fontSize: 14,
                  fontWeight: FontWeight.w500,
                  height: 1,
                  leadingDistribution: TextLeadingDistribution.even,
                ),
              ),
            );

    if (label != null && onCountTap != null) {
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          InkWell(
            onTap: isLoading ? null : onTap,
            borderRadius: radius,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(4, 4, 2, 4),
              child: iconWidget,
            ),
          ),
          InkWell(
            onTap: onCountTap,
            borderRadius: radius,
            child: Container(
              height: 28,
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Center(widthFactor: 1, child: label),
            ),
          ),
        ],
      );
    }

    return InkWell(
      onTap: isLoading ? null : onTap,
      borderRadius: radius,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            iconWidget,
            if (label != null) ...[const SizedBox(width: 6), label],
          ],
        ),
      ),
    );
  }
}
