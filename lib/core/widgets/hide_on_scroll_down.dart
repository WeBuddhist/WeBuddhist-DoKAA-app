import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollDirection;

/// Tells [builder] to hide a bar while the vertical content it builds
/// scrolls down, and to show it again on the way up or once the content
/// comes to rest at its top. Pair it with a `SlideAwayHeader`.
///
/// A drag down a list starts at its top, so scrolling down hides the bar
/// even there; only coming to rest back at the top brings it back.
class HideOnScrollDown extends StatefulWidget {
  const HideOnScrollDown({
    super.key,
    required this.view,
    required this.builder,
  });

  /// What the content shows. When it changes the bar comes back, since the
  /// new content may not scroll at all.
  final Object? view;

  final Widget Function(BuildContext context, bool hidden) builder;

  @override
  State<HideOnScrollDown> createState() => _HideOnScrollDownState();
}

class _HideOnScrollDownState extends State<HideOnScrollDown> {
  bool _hidden = false;

  @override
  void didUpdateWidget(HideOnScrollDown oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.view != widget.view) _hidden = false;
  }

  bool _onUserScroll(UserScrollNotification notification) {
    if (notification.metrics.axis != Axis.vertical) return false;
    final atTop =
        notification.metrics.pixels <= notification.metrics.minScrollExtent;
    final next = switch (notification.direction) {
      ScrollDirection.reverse => true,
      ScrollDirection.forward => false,
      ScrollDirection.idle => _hidden && !atTop,
    };
    if (next != _hidden) setState(() => _hidden = next);
    return false;
  }

  @override
  Widget build(BuildContext context) {
    return NotificationListener<UserScrollNotification>(
      onNotification: _onUserScroll,
      child: widget.builder(context, _hidden),
    );
  }
}
