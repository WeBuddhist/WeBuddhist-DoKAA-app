import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kIsWeb;

/// Platform checks that are safe on web, where any `Platform.*` getter from
/// dart:io throws. On web every `is*` is false. Use this instead of
/// `Platform` directly.
abstract final class PlatformInfo {
  static bool get isWeb => kIsWeb;
  static bool get isAndroid => !kIsWeb && Platform.isAndroid;
  static bool get isIOS => !kIsWeb && Platform.isIOS;
  static bool get isMacOS => !kIsWeb && Platform.isMacOS;

  /// `web` on web, else dart:io's name (`ios`, `android`, …).
  static String get operatingSystem =>
      kIsWeb ? 'web' : Platform.operatingSystem;

  static String get operatingSystemVersion =>
      kIsWeb ? '' : Platform.operatingSystemVersion;
}
