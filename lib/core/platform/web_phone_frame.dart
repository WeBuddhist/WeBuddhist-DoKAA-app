import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Web preview only: shows the app at phone size (390×844) in the middle of
/// the browser window, so it lays out like a phone however wide the window
/// is. Browser-driving AI agents can't resize the window themselves.
class WebPhoneFrame extends StatelessWidget {
  const WebPhoneFrame({super.key, required this.child});

  static const Size phoneSize = Size(390, 844);

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final MediaQueryData media = MediaQuery.of(context);
    final Size size = Size(
      math.min(phoneSize.width, media.size.width),
      math.min(phoneSize.height, media.size.height),
    );
    return ColoredBox(
      color: const Color(0xFF1F1F1F),
      child: Center(
        child: SizedBox.fromSize(
          size: size,
          child: MediaQuery(
            data: media.copyWith(size: size),
            child: ClipRect(child: child),
          ),
        ),
      ),
    );
  }
}
