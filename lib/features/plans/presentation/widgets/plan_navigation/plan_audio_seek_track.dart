import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_pecha/core/extensions/context_ext.dart';
import 'package:flutter_pecha/core/theme/app_colors.dart';

/// Height of the seek track's touch area.
///
/// The design asks for 44, but the bar has 36 between its top edge and the
/// speed / repeat row. Taller would steal the top of those buttons' taps.
const double planSeekTrackHeight = 36;

/// Where the idle thumb's centre stops at each end of the track.
const double _inset = 6;

/// The playback fraction under [dx] on a track [width] wide.
///
/// Both ends are inset by the idle thumb's radius, as the track is painted,
/// so a finger on the thumb maps to where the thumb already is. A track too
/// narrow for the thumb shrinks the inset to half its width.
double planSeekFractionAt(double dx, double width) {
  if (width <= 0) return 0;
  final inset = math.min(_inset, width / 2);
  final span = width - inset * 2;
  if (span <= 0) return 0;
  return ((dx - inset) / span).clamp(0.0, 1.0);
}

/// The progress line under the audio player, which can be tapped or dragged.
///
/// Tap jumps; drag scrubs and jumps on release. While a finger is down the
/// line thickens, the thumb grows with a halo, and a bubble over the thumb
/// shows [heldLabel]. The owner keeps the held spot: [onHold] reports every
/// move, then [onRelease] the spot to seek to, or [onCancel] when the gesture
/// was lost and nothing should move.
///
/// With [enabled] false it is the plain line and ignores touches.
class PlanAudioSeekTrack extends StatefulWidget {
  const PlanAudioSeekTrack({
    super.key,
    required this.fraction,
    required this.color,
    required this.enabled,
    required this.heldLabel,
    required this.onHold,
    required this.onRelease,
    required this.onCancel,
  });

  /// Where the thumb sits, 0 to 1. The owner passes the held spot while a
  /// finger is down.
  final double fraction;

  final Color color;
  final bool enabled;

  /// Time at the thumb, shown in the bubble while held.
  final String heldLabel;

  final ValueChanged<double> onHold;
  final ValueChanged<double> onRelease;
  final VoidCallback onCancel;

  @override
  State<PlanAudioSeekTrack> createState() => _PlanAudioSeekTrackState();
}

class _PlanAudioSeekTrackState extends State<PlanAudioSeekTrack>
    with SingleTickerProviderStateMixin {
  late final AnimationController _press = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 180),
  );
  late final Animation<double> _t = CurvedAnimation(
    parent: _press,
    curve: Curves.easeOut,
  );

  bool _held = false;
  bool _dragging = false;
  double _width = 0;

  @override
  void didUpdateWidget(covariant PlanAudioSeekTrack oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Disabled mid-gesture (the recording changed, or started loading).
    // This runs while the owner builds, so tell it after the frame.
    if (!widget.enabled && _held) {
      _held = false;
      _dragging = false;
      _press.reverse();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) widget.onCancel();
      });
    }
  }

  @override
  void dispose() {
    _press.dispose();
    super.dispose();
  }

  double _fractionAt(Offset local) => planSeekFractionAt(local.dx, _width);

  void _hold(Offset local) {
    if (!_held) {
      _held = true;
      HapticFeedback.selectionClick();
      _press.forward();
    }
    widget.onHold(_fractionAt(local));
  }

  void _finish({Offset? at, bool cancelled = false}) {
    if (!_held) return;
    _held = false;
    _dragging = false;
    _press.reverse();
    if (cancelled || at == null) {
      widget.onCancel();
    } else {
      widget.onRelease(_fractionAt(at));
    }
  }

  Offset? _lastDrag;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final bubbleColor = dark ? AppColors.seekBubbleDark : AppColors.seekBubble;
    final bubbleText =
        dark ? AppColors.seekBubbleTextDark : AppColors.seekBubbleText;

    return LayoutBuilder(
      builder: (context, constraints) {
        _width = constraints.maxWidth.isFinite ? constraints.maxWidth : 0;
        final track = AnimatedBuilder(
          animation: _t,
          builder:
              (context, _) => _TrackWithBubble(
                t: _t.value,
                fraction: widget.fraction,
                color: widget.color,
                label: widget.heldLabel,
                bubbleColor: bubbleColor,
                bubbleTextColor: bubbleText,
              ),
        );
        if (!widget.enabled) return track;

        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          // Screen readers get the owner's slider actions instead: a
          // double-tap would otherwise seek to wherever the node's centre is.
          excludeFromSemantics: true,
          onTapDown: (d) => _hold(d.localPosition),
          onTapUp: (d) => _finish(at: d.localPosition),
          // A drag that wins the arena cancels the tap; the drag carries on.
          onTapCancel: () {
            if (!_dragging) _finish(cancelled: true);
          },
          onHorizontalDragStart: (d) {
            _dragging = true;
            _lastDrag = d.localPosition;
            _hold(d.localPosition);
          },
          onHorizontalDragUpdate: (d) {
            _lastDrag = d.localPosition;
            widget.onHold(_fractionAt(d.localPosition));
          },
          onHorizontalDragEnd: (_) => _finish(at: _lastDrag),
          onHorizontalDragCancel: () => _finish(cancelled: true),
          child: track,
        );
      },
    );
  }
}

/// The painted line, plus the time bubble above it once held.
class _TrackWithBubble extends StatelessWidget {
  const _TrackWithBubble({
    required this.t,
    required this.fraction,
    required this.color,
    required this.label,
    required this.bubbleColor,
    required this.bubbleTextColor,
  });

  /// 0 idle, 1 fully pressed.
  final double t;
  final double fraction;
  final Color color;
  final String label;
  final Color bubbleColor;
  final Color bubbleTextColor;

  @override
  Widget build(BuildContext context) {
    final paint = CustomPaint(
      painter: _SeekTrackPainter(t: t, fraction: fraction, color: color),
      // Full width: inside the Stack below, constraints are loose.
      child: const SizedBox(
        width: double.infinity,
        height: planSeekTrackHeight,
      ),
    );
    if (t == 0) return paint;

    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final inset = math.min(_inset, width / 2);
        final thumbX = inset + (width - inset * 2) * fraction.clamp(0.0, 1.0);
        // Bubble bottom: 7 px over the line's centre at rest, 19 px pressed
        // (the mock's 26 → 38 px from the top of a 16 px track).
        final bottom = planSeekTrackHeight / 2 + lerpDouble(7, 19, t)!;

        return Stack(
          clipBehavior: Clip.none,
          children: [
            paint,
            Positioned(
              bottom: bottom,
              left: 0,
              right: 0,
              child: IgnorePointer(
                child: Opacity(
                  opacity: t,
                  child: CustomSingleChildLayout(
                    delegate: _BubbleLayout(centerX: thumbX),
                    child: _Bubble(
                      label: label,
                      color: bubbleColor,
                      textColor: bubbleTextColor,
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _Bubble extends StatelessWidget {
  const _Bubble({
    required this.label,
    required this.color,
    required this.textColor,
  });

  final String label;
  final Color color;
  final Color textColor;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        child: Text(
          label,
          maxLines: 1,
          strutStyle: context.tibetanStrutStyle(14),
          style: TextStyle(
            color: textColor,
            fontSize: 14,
            fontWeight: FontWeight.w600,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ),
    );
  }
}

/// Centres the bubble over the thumb, kept inside the track's width so it
/// does not run off the edge at 0:00 or the end.
class _BubbleLayout extends SingleChildLayoutDelegate {
  _BubbleLayout({required this.centerX});

  final double centerX;

  @override
  Size getSize(BoxConstraints constraints) =>
      Size(constraints.maxWidth, 0);

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      BoxConstraints(maxWidth: constraints.maxWidth);

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    final left = (centerX - childSize.width / 2).clamp(
      0.0,
      math.max(0.0, size.width - childSize.width).toDouble(),
    );
    // Size is 0 tall: hang the bubble upward from the Positioned's bottom.
    return Offset(left, -childSize.height);
  }

  @override
  bool shouldRelayout(covariant _BubbleLayout oldDelegate) =>
      oldDelegate.centerX != centerX;
}

class _SeekTrackPainter extends CustomPainter {
  _SeekTrackPainter({
    required this.t,
    required this.fraction,
    required this.color,
  });

  final double t;
  final double fraction;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0) return;
    // Long clocks and large text can leave the track narrower than the
    // thumb; scale everything down with it rather than throw in clamp().
    final inset = math.min(_inset, size.width / 2);
    final scale = inset / _inset;
    final trackHeight = lerpDouble(3, 8, t)! * scale;
    final thumbRadius = lerpDouble(6, 11, t)! * scale;
    final haloRadius = 18 * t * scale;

    final y = size.height / 2;
    final start = inset;
    final end = size.width - inset;
    final dx = start + (end - start) * fraction.clamp(0.0, 1.0);

    final track =
        Paint()
          ..color = color.withValues(alpha: 0.18)
          ..strokeWidth = trackHeight
          ..strokeCap = StrokeCap.round;
    canvas.drawLine(Offset(start, y), Offset(end, y), track);

    final played =
        Paint()
          ..color = color
          ..strokeWidth = trackHeight
          ..strokeCap = StrokeCap.round;
    canvas.drawLine(Offset(start, y), Offset(dx, y), played);

    if (haloRadius > 0) {
      canvas.drawCircle(
        Offset(dx, y),
        haloRadius,
        Paint()..color = color.withValues(alpha: 0.12),
      );
    }
    canvas.drawCircle(Offset(dx, y), thumbRadius, played);
  }

  @override
  bool shouldRepaint(covariant _SeekTrackPainter oldDelegate) =>
      oldDelegate.t != t ||
      oldDelegate.fraction != fraction ||
      oldDelegate.color != color;
}
