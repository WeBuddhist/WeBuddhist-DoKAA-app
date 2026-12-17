import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_pecha/core/extensions/context_ext.dart';
import 'package:flutter_pecha/core/widgets/verified_tick.dart';
import 'package:flutter_pecha/core/widgets/avatar_fallback.dart';
import 'package:flutter_pecha/core/widgets/cached_network_image_widget.dart';
import 'package:flutter_pecha/features/learn/domain/entities/reel.dart';
import 'package:flutter_pecha/features/learn/presentation/widgets/learn_style.dart';

/// Figma "Post info": the space row and the caption, 10pt apart. The
/// source the reel was cut from opens from the rail.
class ReelPostInfo extends StatelessWidget {
  const ReelPostInfo({
    super.key,
    required this.reel,
    required this.onOpenSpace,
    required this.onJoin,
    this.onOpenDescription,
  });

  final Reel reel;
  final VoidCallback onOpenSpace;
  final VoidCallback onJoin;

  /// Tapping the caption: opens the description panel.
  final VoidCallback? onOpenDescription;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        _SpaceRow(space: reel.space, onOpen: onOpenSpace, onJoin: onJoin),
        if (reel.caption.trim().isNotEmpty) ...[
          const SizedBox(height: 10),
          ReelCaption(text: reel.caption.trim(), onTap: onOpenDescription),
        ],
      ],
    );
  }
}

/// Avatar, name and, until the viewer has joined, the Join pill.
class _SpaceRow extends StatelessWidget {
  const _SpaceRow({
    required this.space,
    required this.onOpen,
    required this.onJoin,
  });

  final ReelSpace space;
  final VoidCallback onOpen;
  final VoidCallback onJoin;

  @override
  Widget build(BuildContext context) {
    final avatarUrl = space.avatarUrl;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(
          child: Semantics(
            button: true,
            // The children are excluded, so the tick's "Verified" is said here.
            label:
                space.isVerified
                    ? '${context.l10n.learn_open_space(space.name)}, '
                        '${context.l10n.space_verified_badge}'
                    : context.l10n.learn_open_space(space.name),
            excludeSemantics: true,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onOpen,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 44),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ClipOval(
                      child: SizedBox.square(
                        dimension: 32,
                        child:
                            avatarUrl == null
                                ? const AvatarFallback(isDark: true, size: 32)
                                : CachedNetworkImageWidget(
                                  imageUrl: avatarUrl,
                                  width: 32,
                                  height: 32,
                                  errorWidget: const AvatarFallback(
                                    isDark: true,
                                    size: 32,
                                  ),
                                ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: SpaceNameWithTick(
                        name: space.name,
                        isVerified: space.isVerified,
                        style: LearnStyle.spaceName(context),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        if (!space.isFollowing) ...[
          const SizedBox(width: 8),
          _JoinPill(onTap: onJoin),
        ],
      ],
    );
  }
}

class _JoinPill extends StatelessWidget {
  const _JoinPill({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        // 44pt tall target around the 26pt pill.
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 9),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: LearnStyle.joinFill,
              border: Border.all(color: LearnStyle.joinBorder),
              borderRadius: BorderRadius.circular(999),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
              child: Text(
                context.l10n.learn_join,
                style: LearnStyle.smallButton(context),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// One line, ellipsized, with "… more" at its end (as YouTube Shorts draws
/// it). Tapping it calls [onTap], which opens the description panel.
class ReelCaption extends StatelessWidget {
  const ReelCaption({super.key, required this.text, this.onTap});

  final String text;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final style = LearnStyle.caption(context);
    final more = context.l10n.learn_caption_more;
    // The line is 20pt; taps up to 12pt above and below it count too, so
    // the target is 44pt without moving the layout. Outermost, so nothing
    // above it turns those taps away.
    return _TallTapTarget(
      extra: 12,
      child: Semantics(
        button: onTap != null,
        hint: onTap == null ? null : context.l10n.learn_description_open,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final painter = TextPainter(
                text: TextSpan(text: text, style: style),
                maxLines: 1,
                textDirection: Directionality.of(context),
                textScaler: MediaQuery.textScalerOf(context),
              )..layout(maxWidth: constraints.maxWidth);
              final clipped = painter.didExceedMaxLines;
              painter.dispose();
              if (!clipped) return Text(text, style: style, maxLines: 1);
              // The line's own ellipsis supplies the "…"; "more" follows it on
              // the same line however short the first line is.
              return Row(
                children: [
                  Flexible(
                    child: Text(
                      text,
                      style: style,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  Text(
                    ' $more',
                    style: style.copyWith(fontWeight: FontWeight.w600),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

/// Takes hits up to [extra] above and below its child, as if they had landed
/// on the child's nearest edge. Only reaches as far as the parent passes
/// hits on: in a column, into the gaps beside it.
class _TallTapTarget extends SingleChildRenderObjectWidget {
  const _TallTapTarget({required this.extra, required super.child});

  final double extra;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderTallTapTarget(extra);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderTallTapTarget renderObject,
  ) {
    renderObject.extra = extra;
  }
}

class _RenderTallTapTarget extends RenderProxyBox {
  _RenderTallTapTarget(this.extra);

  double extra;

  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) {
    if (position.dx < 0 ||
        position.dx > size.width ||
        position.dy < -extra ||
        position.dy > size.height + extra) {
      return false;
    }
    final inside = Offset(position.dx, position.dy.clamp(0.0, size.height));
    if (hitTestChildren(result, position: inside)) {
      result.add(BoxHitTestEntry(this, position));
      return true;
    }
    return false;
  }
}

/// The space row (avatar, name, Join pill) for use outside the post info:
/// the description panel shows the same row.
class ReelSpaceRow extends StatelessWidget {
  const ReelSpaceRow({
    super.key,
    required this.space,
    required this.onOpen,
    required this.onJoin,
  });

  final ReelSpace space;
  final VoidCallback onOpen;
  final VoidCallback onJoin;

  @override
  Widget build(BuildContext context) =>
      _SpaceRow(space: space, onOpen: onOpen, onJoin: onJoin);
}
