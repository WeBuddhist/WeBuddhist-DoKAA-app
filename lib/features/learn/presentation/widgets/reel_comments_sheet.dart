import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_pecha/core/analytics/clarity/clarity.dart';
import 'package:flutter_pecha/core/constants/app_assets.dart';
import 'package:flutter_pecha/core/extensions/context_ext.dart';
import 'package:flutter_pecha/core/widgets/avatar_fallback.dart';
import 'package:flutter_pecha/core/widgets/cached_network_image_widget.dart';
import 'package:flutter_pecha/core/widgets/destructive_confirmation_dialog.dart';
import 'package:flutter_pecha/features/auth/presentation/providers/state_providers.dart';
import 'package:flutter_pecha/features/auth/presentation/widgets/login_drawer.dart';
import 'package:flutter_pecha/features/connect/domain/entities/connect_post_comment.dart';
import 'package:flutter_pecha/features/connect/presentation/utils/connect_relative_time.dart';
import 'package:flutter_pecha/features/connect/presentation/widgets/connect_comment_composer.dart';
import 'package:flutter_pecha/features/group_profile/presentation/providers/group_post_providers.dart';
import 'package:flutter_pecha/features/learn/domain/entities/reel.dart';
import 'package:flutter_pecha/features/learn/presentation/providers/reel_actions.dart';
import 'package:flutter_pecha/features/learn/presentation/providers/reels_providers.dart';
import 'package:flutter_pecha/features/learn/presentation/utils/reel_comment_author.dart';
import 'package:flutter_pecha/features/learn/presentation/widgets/reel_rail.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The comments sheet for a reel: newest first, paged by 20, with the app's
/// comment composer at the bottom. The video keeps playing behind it, but
/// not behind the sign-in drawer a guest gets from it: [onCovered] says when
/// that is open.
Future<void> showReelComments(
  BuildContext context,
  Reel reel, {
  ValueChanged<bool>? onCovered,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    // Names in the thread stay out of session replay, as the feed does.
    builder:
        (_) => ClarityMask(
          child: _ReelCommentsSheet(reel: reel, onCovered: onCovered),
        ),
  );
}

class _ReelCommentsSheet extends ConsumerStatefulWidget {
  const _ReelCommentsSheet({required this.reel, this.onCovered});

  final Reel reel;
  final ValueChanged<bool>? onCovered;

  @override
  ConsumerState<_ReelCommentsSheet> createState() => _ReelCommentsSheetState();
}

class _ReelCommentsSheetState extends ConsumerState<_ReelCommentsSheet> {
  static const _pageSize = 20;

  final _controller = TextEditingController();
  final _focus = FocusNode();
  final _comments = <ConnectPostComment>[];
  int _total = 0;
  bool _loading = true;
  bool _loadingMore = false;
  bool _failed = false;
  bool _submitting = false;

  @override
  void initState() {
    super.initState();
    _total = widget.reel.counts.comments;
    _focus.addListener(_guardGuest);
    _load();
  }

  /// Guests, guest accounts included, can read, but writing asks them to
  /// sign in first.
  void _guardGuest() {
    if (!_focus.hasFocus || ref.read(reelViewerCanCommentProvider)) return;
    _focus.unfocus();
    _askSignIn();
  }

  Future<void> _askSignIn() async {
    widget.onCovered?.call(true);
    try {
      await LoginDrawer.show(context, ref, feature: 'learn_comment');
    } finally {
      widget.onCovered?.call(false);
    }
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _failed = false;
    });
    try {
      final page = await ref
          .read(reelsRemoteDatasourceProvider)
          .fetchComments(widget.reel.id, limit: _pageSize);
      if (!mounted) return;
      setState(() {
        // Comments sent while this was loading may be newer than the page.
        final fetched = {for (final c in page.comments) c.id};
        final sent = _comments.where((c) => !fetched.contains(c.id)).toList();
        _comments
          ..clear()
          ..addAll(sent)
          ..addAll(page.comments);
        _total = page.total + sent.length;
        _loading = false;
      });
      ref.read(reelActionsProvider).setCommentCount(widget.reel.id, _total);
    } catch (_) {
      if (mounted) {
        setState(() {
          _loading = false;
          _failed = true;
        });
      }
    }
  }

  Future<void> _loadMore() async {
    if (_loadingMore || _comments.length >= _total) return;
    setState(() => _loadingMore = true);
    try {
      final page = await ref
          .read(reelsRemoteDatasourceProvider)
          .fetchComments(
            widget.reel.id,
            skip: _comments.length,
            limit: _pageSize,
          );
      if (!mounted) return;
      final seen = {for (final c in _comments) c.id};
      setState(() {
        _comments.addAll(page.comments.where((c) => seen.add(c.id)));
        _total = page.total;
      });
    } catch (_) {
      // The next scroll to the end tries again.
    } finally {
      if (mounted) setState(() => _loadingMore = false);
    }
  }

  Future<void> _submit() async {
    final text = _controller.text.trim();
    if (text.isEmpty || _submitting) return;
    if (!ref.read(reelViewerCanCommentProvider)) {
      _askSignIn();
      return;
    }
    setState(() => _submitting = true);
    try {
      final comment = await ref
          .read(reelsRemoteDatasourceProvider)
          .addComment(widget.reel.id, text);
      if (!mounted) return;
      _controller.clear();
      setState(() {
        _comments.insert(0, comment);
        _total += 1;
      });
      ref.read(reelActionsProvider).setCommentCount(widget.reel.id, _total);
    } catch (_) {
      // What they typed stays in the field so they can send it again.
      if (mounted) _showFailed();
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  Future<void> _delete(ConnectPostComment comment) async {
    final l10n = context.l10n;
    // The server's answer when the comment is someone else's: the app only
    // guesses whose a comment is (see [isReelCommentMine]).
    var notYours = false;
    final deleted = await showDestructiveConfirmationDialog(
      context,
      title: l10n.connect_comment_delete_title,
      message: l10n.connect_comment_delete_message,
      confirmLabel: l10n.learn_comment_delete,
      onConfirmed: () async {
        try {
          await ref
              .read(reelsRemoteDatasourceProvider)
              .deleteComment(comment.id);
          return true;
        } catch (e) {
          notYours = e is DioException && e.response?.statusCode == 403;
          return false;
        }
      },
    );
    if (!mounted) return;
    if (deleted != true) {
      if (deleted == false) {
        _showFailed(notYours ? l10n.learn_comment_delete_not_yours : null);
      }
      return;
    }
    setState(() {
      _comments.removeWhere((c) => c.id == comment.id);
      _total = (_total - 1).clamp(0, 1 << 31);
    });
    ref.read(reelActionsProvider).setCommentCount(widget.reel.id, _total);
  }

  void _showFailed([String? message]) {
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(content: Text(message ?? context.l10n.learn_action_failed)),
    );
  }

  @override
  void dispose() {
    _focus
      ..removeListener(_guardGuest)
      ..dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final viewer = ref.watch(userProvider).user;
    // Whoever may publish in the reel's space (`can_create_content`: its
    // owner, admins and authors, and super admins) can delete anyone's
    // comment; everyone else only their own. Guests aren't asked.
    final spaceId = widget.reel.space.id;
    final moderates =
        spaceId.isNotEmpty &&
        (ref
                .watch(groupMyPermissionProvider(spaceId))
                .valueOrNull
                ?.canCreateContent ??
            false);
    final height = MediaQuery.sizeOf(context).height * 0.7;

    final Widget body;
    if (_loading) {
      body = const Center(child: CircularProgressIndicator());
    } else if (_failed) {
      body = Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(l10n.learn_comments_error),
            const SizedBox(height: 12),
            OutlinedButton(onPressed: _load, child: Text(l10n.learn_retry)),
          ],
        ),
      );
    } else if (_comments.isEmpty) {
      body = Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            l10n.learn_comments_empty,
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium,
          ),
        ),
      );
    } else {
      body = NotificationListener<ScrollNotification>(
        onNotification: (n) {
          if (n.metrics.extentAfter < 300) _loadMore();
          return false;
        },
        child: ListView.separated(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
          itemCount: _comments.length + (_loadingMore ? 1 : 0),
          separatorBuilder: (_, _) => const SizedBox(height: 16),
          itemBuilder: (context, i) {
            if (i == _comments.length) {
              return const Center(
                child: Padding(
                  padding: EdgeInsets.all(8),
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              );
            }
            final comment = _comments[i];
            final own = isReelCommentMine(comment, viewer);
            return _CommentTile(
              comment: comment,
              onDelete: own || moderates ? () => _delete(comment) : null,
            );
          },
        ),
      );
    }

    return SizedBox(
      height: height,
      child: Column(
        children: [
          Text(
            _total > 0
                ? '${l10n.learn_comments} · ${reelCount(context, _total)}'
                : l10n.learn_comments,
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 8),
          const Divider(height: 1),
          Expanded(child: body),
          ConnectCommentComposer(
            controller: _controller,
            focusNode: _focus,
            isSubmitting: _submitting,
            onSubmit: _submit,
          ),
        ],
      ),
    );
  }
}

class _CommentTile extends StatelessWidget {
  const _CommentTile({required this.comment, this.onDelete});

  final ConnectPostComment comment;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final avatarUrl = comment.user.avatarUrl;
    final time = ConnectRelativeTime.format(context, comment.createdAt);
    final muted = theme.textTheme.bodySmall?.color?.withValues(alpha: 0.7);

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ClipOval(
          child: SizedBox.square(
            dimension: 32,
            child:
                avatarUrl == null || avatarUrl.trim().isEmpty
                    ? AvatarFallback(isDark: isDark, size: 32, iconSize: 16)
                    : CachedNetworkImageWidget(
                      imageUrl: avatarUrl,
                      width: 32,
                      height: 32,
                      errorWidget: AvatarFallback(isDark: isDark, size: 32),
                    ),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text.rich(
                TextSpan(
                  children: [
                    TextSpan(
                      text: reelCommentAuthorName(
                        comment.user,
                        fallback: context.l10n.group_chat_unknown_sender,
                      ),
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    if (time.isNotEmpty)
                      TextSpan(text: '  $time', style: TextStyle(color: muted)),
                  ],
                ),
                style: theme.textTheme.bodySmall,
              ),
              const SizedBox(height: 2),
              Text(comment.text, style: theme.textTheme.bodyMedium),
            ],
          ),
        ),
        if (onDelete != null)
          IconButton(
            tooltip: context.l10n.learn_comment_delete,
            visualDensity: VisualDensity.compact,
            onPressed: onDelete,
            icon: Icon(AppAssets.trash, size: 20, color: muted),
          ),
      ],
    );
  }
}
