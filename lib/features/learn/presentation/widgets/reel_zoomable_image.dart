import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_pecha/core/analytics/clarity/clarity.dart';
import 'package:flutter_pecha/features/learn/presentation/widgets/learn_style.dart';

/// Pinch to zoom a carousel image, the way Instagram's feed does it: the
/// image lifts above the whole screen (rail, post info, nav bar), follows
/// the fingers, and springs back to its place when they let go.
///
/// The second finger may land a moment after the first: the pinch is
/// claimed as soon as two fingers spread apart, before the carousel or the
/// feed pager has moved far enough to take the gesture. One-finger swipes,
/// taps and double-taps are left to the widgets around it.
class ReelZoomableImage extends StatefulWidget {
  const ReelZoomableImage({
    super.key,
    required this.child,
    this.maxScale = 4,
    this.onZoomStart,
    this.onZoomEnd,
  });

  final Widget child;
  final double maxScale;

  /// The image has lifted off the page.
  final VoidCallback? onZoomStart;

  /// The image is back in its place.
  final VoidCallback? onZoomEnd;

  @override
  State<ReelZoomableImage> createState() => _ReelZoomableImageState();
}

class _ReelZoomableImageState extends State<ReelZoomableImage>
    with SingleTickerProviderStateMixin {
  /// Moves [ReelZoomableImage.child] into the overlay and back, so the
  /// loaded image isn't rebuilt or fetched again.
  final _childKey = GlobalKey();
  final _zoom = ValueNotifier(_Zoom.none);
  late final _recognizer =
      _PinchZoomRecognizer(debugOwner: this)
        ..onStart = _start
        ..onUpdate = _update
        ..onEnd = _end;
  /// Made in [initState], not on first use: a lazy one would first be made
  /// by [dispose] for an image never zoomed, when its ticker can no longer
  /// look up the tree.
  late final AnimationController _back;

  OverlayEntry? _entry;
  RenderBox? _overlayBox;

  /// Where the image sits, in the overlay's coordinates.
  Rect _rect = Rect.zero;

  /// The fingers and the zoom when they last changed in number.
  _Pinch? _anchor;
  _Zoom _anchorZoom = _Zoom.none;
  _Zoom _releasedAt = _Zoom.none;

  bool get _lifted => _entry != null;
  bool _rebuildLiftedScheduled = false;

  @override
  void initState() {
    super.initState();
    _back =
        AnimationController(vsync: this)
          ..addListener(_onBack)
          ..addStatusListener((status) {
            if (status == AnimationStatus.completed) _settle();
          });
  }

  @override
  void didUpdateWidget(covariant ReelZoomableImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    // The lifted layer lives in the root overlay, outside this subtree, so
    // it can't be marked dirty while this one builds: it catches up just
    // after the frame.
    if (!_lifted || _rebuildLiftedScheduled) return;
    _rebuildLiftedScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _rebuildLiftedScheduled = false;
      _entry?.markNeedsBuild();
    });
  }

  @override
  void dispose() {
    final wasLifted = _lifted;
    // Disposing the recognizer ends any pinch; there's nothing left to
    // spring back.
    _recognizer
      ..onStart = null
      ..onUpdate = null
      ..onEnd = null
      ..dispose();
    _removeEntry();
    _back.dispose();
    if (wasLifted) {
      // The lifted layer listens to [_zoom] until its entry leaves the
      // overlay after this frame; it's dropped with this state instead.
      // The page around it mustn't wait for an image that's gone.
      widget.onZoomEnd?.call();
    } else {
      _zoom.dispose();
    }
    super.dispose();
  }

  void _start(_Pinch pinch) {
    if (_lifted) {
      // Caught again while springing back: carry on from where it is.
      _back.stop();
    } else {
      final overlay = Overlay.maybeOf(context, rootOverlay: true);
      final box = context.findRenderObject() as RenderBox?;
      final overlayBox = overlay?.context.findRenderObject() as RenderBox?;
      if (overlay == null || box == null || overlayBox == null) return;
      _overlayBox = overlayBox;
      _rect = box.localToGlobal(Offset.zero, ancestor: overlayBox) & box.size;
      _zoom.value = _Zoom.none;
      _entry = OverlayEntry(builder: _buildLifted);
      overlay.insert(_entry!);
      setState(() {});
      widget.onZoomStart?.call();
    }
    _anchor = pinch;
    _anchorZoom = _zoom.value;
  }

  void _update(_Pinch pinch) {
    final anchor = _anchor;
    if (anchor == null) return;
    if (pinch.count != anchor.count) {
      // A finger landed or lifted: keep the image where it is and measure
      // from here, so it doesn't jump.
      _anchor = pinch;
      _anchorZoom = _zoom.value;
      return;
    }
    final from = _anchorZoom;
    // The point of the image that was under the fingers stays under them.
    final under = (_local(anchor.focal) - from.offset) / from.scale;
    final ratio =
        anchor.spread > 0 && pinch.spread > 0
            ? pinch.spread / anchor.spread
            : 1.0;
    final scale = (from.scale * ratio).clamp(1.0, widget.maxScale);
    _zoom.value = _Zoom(scale, _local(pinch.focal) - under * scale);
  }

  void _end() {
    if (!_lifted) return;
    _anchor = null;
    _remeasure();
    final duration = LearnMotion.of(context)(LearnMotion.resize);
    if (duration == Duration.zero) {
      _settle();
      return;
    }
    _releasedAt = _zoom.value;
    _back
      ..duration = duration
      ..forward(from: 0);
  }

  /// The page may move under the lifted image (a pager still settling when
  /// the pinch began); spring back to where it is now, every frame.
  void _remeasure() {
    final box = context.findRenderObject() as RenderBox?;
    final overlayBox = _overlayBox;
    if (box == null || !box.attached || overlayBox == null) return;
    if (!overlayBox.attached || !box.hasSize) return;
    final rect =
        box.localToGlobal(Offset.zero, ancestor: overlayBox) & box.size;
    final shift = _rect.topLeft - rect.topLeft;
    if (shift == Offset.zero && rect.size == _rect.size) return;
    _rect = rect;
    _releasedAt = _releasedAt.shifted(shift);
    _zoom.value = _zoom.value.shifted(shift);
  }

  void _onBack() {
    _remeasure();
    final t = LearnMotion.enter.transform(_back.value);
    _zoom.value = _Zoom.lerp(_releasedAt, _Zoom.none, t);
  }

  void _settle() {
    if (!_lifted) return;
    _removeEntry();
    _zoom.value = _Zoom.none;
    if (mounted) setState(() {});
    widget.onZoomEnd?.call();
  }

  void _removeEntry() {
    _entry
      ?..remove()
      ..dispose();
    _entry = null;
  }

  Offset _local(Offset global) =>
      (_overlayBox?.globalToLocal(global) ?? global) - _rect.topLeft;

  /// A finger on the page, or on the lifted layer over the rest of the
  /// screen.
  void _addPointer(PointerDownEvent event) {
    if (mounted) _recognizer.addPointer(event);
  }

  Widget _buildLifted(BuildContext context) {
    // Fingers landing anywhere while the image is lifted join the pinch;
    // they never reach the rail, post info, nav or pagers under it.
    return Listener(
      behavior: HitTestBehavior.opaque,
      onPointerDown: _addPointer,
      // The page keeps the image's label; this copy isn't read twice.
      child: ExcludeSemantics(
        child: ValueListenableBuilder<_Zoom>(
          valueListenable: _zoom,
          builder: (context, zoom, child) {
            final dim = ((zoom.scale - 1) / 0.5).clamp(0.0, 1.0);
            return Stack(
              children: [
                Positioned.fill(
                  child: ColoredBox(
                    color: LearnStyle.scrim.withValues(
                      alpha: LearnStyle.scrim.a * dim,
                    ),
                  ),
                ),
                Positioned.fromRect(
                  rect: _rect,
                  child: Transform(transform: zoom.matrix, child: child),
                ),
              ],
            );
          },
          // The lifted copy is in the root overlay, outside the Learn
          // screen's ClarityMask, so it is masked on its own: session replay
          // never shows a teaching, zoomed or not (WeBuddhist-app#1344).
          child: ClarityMask(
            child: KeyedSubtree(key: _childKey, child: widget.child),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // The pagers read their touch slop from here too.
    _recognizer.gestureSettings = MediaQuery.maybeGestureSettingsOf(context);
    return Listener(
      // Pinches start anywhere on the page, letterbox included.
      behavior: HitTestBehavior.opaque,
      onPointerDown: _addPointer,
      child:
          _lifted
              ? SizedBox.fromSize(size: _rect.size)
              : KeyedSubtree(key: _childKey, child: widget.child),
    );
  }
}

/// Scale about the image's top-left corner, then move by [offset].
class _Zoom {
  const _Zoom(this.scale, this.offset);

  static const none = _Zoom(1, Offset.zero);

  final double scale;
  final Offset offset;

  Matrix4 get matrix =>
      Matrix4.diagonal3Values(scale, scale, 1)
        ..setTranslationRaw(offset.dx, offset.dy, 0);

  /// The same place on screen, measured from a corner moved by -[by].
  _Zoom shifted(Offset by) => _Zoom(scale, offset + by);

  static _Zoom lerp(_Zoom a, _Zoom b, double t) => _Zoom(
    a.scale + (b.scale - a.scale) * t,
    Offset.lerp(a.offset, b.offset, t)!,
  );
}

/// The fingers on the image: their centre and how far apart they are, in
/// global coordinates.
class _Pinch {
  const _Pinch(this.focal, this.spread, this.count);

  final Offset focal;

  /// Twice the mean distance from [focal]: the gap between two fingers.
  /// Zero with one finger.
  final double spread;
  final int count;
}

/// Claims the gesture only when two or more fingers spread apart, so a
/// second finger that lands late still makes a pinch.
///
/// The carousel and the feed are pagers: their drag recognizers take a
/// gesture once the fingers have moved more than the touch slop along their
/// axis. That slop comes from the platform through
/// [MediaQuery.gestureSettingsOf] (about 8pt on Android; [kTouchSlop],
/// 18pt, elsewhere), and a pager that hasn't won yet keeps counting the
/// first finger's drift after the second lands (on Android only the latest
/// finger moves it from then on; on iOS the average of the outermost ones,
/// which a pinch cancels out).
///
/// So this one claims a spread of half the slop, or any real spread once
/// the fingers have together travelled half the slop along either axis,
/// and it sees each move before the pagers do (it's deeper in the hit
/// test), so it claims on the event that would otherwise page. It never
/// claims with one finger or a pinch-in, so one-finger swipes page as
/// before. Until it claims, it holds nothing: on lift it gives the pointer
/// up before the arena is swept, so a tap or a double-tap on the image
/// still reaches `ReelChrome`.
///
/// COORDINATOR: the clean-view session adds a pinch-IN recognizer on the
/// media in `reel_chrome.dart`. This one claims only spreads (zoom in, scale
/// > 1); clean view should claim only when the fingers close (scale < 1),
/// and must not accept on a spread or on one-finger pans (a plain
/// [ScaleGestureRecognizer] does both, past kScaleSlop / kPanSlop), or it
/// will race this one and the pagers. Both can sit in the same arena.
class _PinchZoomRecognizer extends OneSequenceGestureRecognizer {
  _PinchZoomRecognizer({super.debugOwner});

  /// The least spread, in logical pixels, that counts as fingers moving
  /// apart rather than jitter.
  static const minSpread = 0.5;

  void Function(_Pinch pinch)? onStart;
  void Function(_Pinch pinch)? onUpdate;
  VoidCallback? onEnd;

  final _points = <int, Offset>{};
  final _downAt = <int, Offset>{};

  /// Per axis, how far fingers that have since lifted or been taken by a
  /// pager had moved.
  Offset _gone = Offset.zero;

  /// The pagers' touch slop for this sequence.
  double? _slop;

  /// The spread when the current set of fingers was complete; null with
  /// fewer than two.
  double? _startSpread;
  bool _zooming = false;

  /// The two fingers that started the zoom, while it lasts. Fingers that
  /// land later are held (so they press nothing under the image) but don't
  /// move it, and the zoom ends once both of these have lifted.
  final _zoomFingers = <int>{};

  /// The fingers the pinch is measured from: the zoom's own while zooming,
  /// else the first two down.
  Iterable<Offset> get _pinchPoints =>
      _zooming
          ? [
            for (final pointer in _zoomFingers)
              if (_points[pointer] case final at?) at,
          ]
          : _points.values.take(2);

  _Pinch get _pinch {
    final points = _pinchPoints.toList();
    final count = points.length;
    if (count == 0) return const _Pinch(Offset.zero, 0, 0);
    var focal = Offset.zero;
    for (final p in points) {
      focal += p;
    }
    focal /= count.toDouble();
    var spread = 0.0;
    if (count >= 2) {
      for (final p in points) {
        spread += (p - focal).distance;
      }
      spread = 2 * spread / count;
    }
    return _Pinch(focal, spread, count);
  }

  void _restartSpread() {
    _startSpread = _points.length >= 2 ? _pinch.spread : null;
  }

  /// At least as far as any pager has counted the fingers moving, along its
  /// axis, whatever its multitouch strategy: every finger's distance from
  /// where it landed, added up.
  double get _travel {
    var dx = _gone.dx;
    var dy = _gone.dy;
    for (final MapEntry(key: pointer, value: at) in _points.entries) {
      final moved = at - (_downAt[pointer] ?? at);
      dx += moved.dx.abs();
      dy += moved.dy.abs();
    }
    return dx > dy ? dx : dy;
  }

  void _forget(int pointer) {
    final at = _points.remove(pointer);
    final down = _downAt.remove(pointer);
    if (at != null && down != null) {
      final moved = at - down;
      _gone += Offset(moved.dx.abs(), moved.dy.abs());
    }
  }

  bool get _shouldClaim {
    final start = _startSpread;
    if (start == null) return false;
    final growth = _pinch.spread - start;
    final half = (_slop ?? kTouchSlop) / 2;
    return growth > half || (growth > minSpread && _travel >= half);
  }

  @override
  void addAllowedPointer(PointerDownEvent event) {
    super.addAllowedPointer(event);
    _slop ??= computeHitSlop(event.kind, gestureSettings);
    _points[event.pointer] = event.position;
    _downAt[event.pointer] = event.position;
    if (_zooming) {
      // A finger joining a zoom is held, so it presses nothing under the
      // image, but it doesn't move the zoom.
      resolvePointer(event.pointer, GestureDisposition.accepted);
    } else {
      _restartSpread();
    }
  }

  @override
  void handleEvent(PointerEvent event) {
    if (!_points.containsKey(event.pointer)) return;
    if (event is PointerMoveEvent) {
      _points[event.pointer] = event.position;
      if (_zooming) {
        onUpdate?.call(_pinch);
      } else if (_shouldClaim) {
        _zoomFingers.addAll(_points.keys.take(2));
        _zooming = true;
        resolve(GestureDisposition.accepted);
        onStart?.call(_pinch);
      }
    } else if (event is PointerUpEvent || event is PointerCancelEvent) {
      _forget(event.pointer);
      if (_zooming) {
        if (_zoomFingers.remove(event.pointer)) {
          if (_zoomFingers.isEmpty) {
            // Both zoom fingers are up: the zoom is over, though held extra
            // fingers stay held until they lift.
            _zooming = false;
            onEnd?.call();
          } else {
            onUpdate?.call(_pinch);
          }
        }
      } else {
        // Not a pinch: let go before the arena is swept, or a tap here would
        // be ours by default.
        resolvePointer(event.pointer, GestureDisposition.rejected);
        _restartSpread();
      }
      stopTrackingPointer(event.pointer);
    }
  }

  @override
  void acceptGesture(int pointer) {}

  @override
  void rejectGesture(int pointer) {
    // Another recognizer (a pager) took this finger; it can't zoom.
    _forget(pointer);
    if (!_zooming) _restartSpread();
    stopTrackingPointer(pointer);
  }

  @override
  void didStopTrackingLastPointer(int pointer) {
    _points.clear();
    _downAt.clear();
    _zoomFingers.clear();
    _gone = Offset.zero;
    _slop = null;
    _startSpread = null;
    if (_zooming) {
      _zooming = false;
      onEnd?.call();
    }
  }

  @override
  String get debugDescription => 'reel pinch zoom';
}
