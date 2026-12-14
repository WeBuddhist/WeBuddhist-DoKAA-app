// ignore_for_file: constant_identifier_names
import 'package:flutter/widgets.dart';

/// Web stand-in for clarity_flutter, which has no web support. Every call
/// does nothing and the widgets render their child.

/// Mirrors clarity_flutter's LogLevel names.
enum LogLevel { Verbose, Debug, Info, Warning, Error, None }

class ClarityConfig {
  ClarityConfig({
    required this.projectId,
    this.logLevel = LogLevel.Info,
    this.userId,
  });

  final String projectId;
  final LogLevel logLevel;
  final String? userId;

  /// False, so callers skip starting Clarity.
  bool isProjectIdValid() => false;
}

class Clarity {
  Clarity._();

  static bool setCustomUserId(String customUserId) => false;
  static bool setCustomTag(String key, String value) => false;
  static bool setCustomTags(String key, Iterable<String> values) => false;
  static bool sendCustomEvent(String value) => false;
  static bool setCurrentScreenName(String? screenName) => false;
  static bool startNewSession(void Function(String sessionId) callback) =>
      false;
}

class ClarityWidget extends StatelessWidget {
  const ClarityWidget({
    super.key,
    required this.app,
    required this.clarityConfig,
  });

  final Widget app;
  final ClarityConfig clarityConfig;

  @override
  Widget build(BuildContext context) => app;
}

class ClarityMask extends StatelessWidget {
  const ClarityMask({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => child;
}

class ClarityUnmask extends StatelessWidget {
  const ClarityUnmask({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => child;
}
