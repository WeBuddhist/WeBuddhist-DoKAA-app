// Shared set-up for the integration tests (see TESTING.md).
//
// Runs the real app (lib/main.dart's initServices + appRoot) on the iOS
// Simulator against the test server (.env.staging) or, with
// --dart-define=E2E_ENV=dev, the dev server (.env.dev). Never production. Native
// sheets and permission prompts never appear: the plugins that would show one
// are answered here instead, and what the app asked for is recorded.
//
// Ported from Bojang's integration_test/support/harness.dart (48b07d53f3).

import 'dart:io';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_crashlytics/firebase_crashlytics.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_pecha/env.dart';
import 'package:flutter_pecha/main.dart' as app;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus_platform_interface/share_plus_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher_platform_interface/link.dart';
import 'package:url_launcher_platform_interface/url_launcher_platform_interface.dart';

/// The only API hosts the tests may use (test and dev). Anything else,
/// production above all, is refused however the URL is written.
const allowedApiHosts = {'test.api.webuddhist.com', 'dev.api.webuddhist.com'};

/// The host of the API the loaded settings point at, lower-cased.
String get apiHost =>
    Uri.tryParse(Env.apiBaseUrl.trim())?.host.toLowerCase() ?? '';

/// Which server the tests use, set by ci/scripts/e2e.sh --env.
const e2eEnv = String.fromEnvironment('E2E_ENV', defaultValue: 'test');

/// The settings file for [e2eEnv]. Production has none on purpose.
const _envFiles = {'test': '.env.staging', 'dev': '.env.dev'};

late IntegrationTestWidgetsFlutterBinding binding;

/// Platform calls the app made, by channel, since the app was launched.
final Map<String, List<MethodCall>> channelCalls = {};

/// URLs the app tried to open (the fake launcher opens nothing).
final List<String> launchedUrls = [];

/// Texts and files the app tried to share (the fake share sheet shows nothing).
final List<ShareParams> sharedItems = [];

IntegrationTestWidgetsFlutterBinding initBinding() {
  binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  // Timers, network and animations run in real time.
  binding.framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;
  return binding;
}

/// Loads the settings for [e2eEnv], with analytics off so test taps are not
/// counted as real use. Fails if they point at production.
Future<void> loadTestEnv() async {
  final file = _envFiles[e2eEnv];
  if (file == null) {
    fail('E2E_ENV=$e2eEnv: use one of ${_envFiles.keys.join(', ')}.');
  }
  await dotenv.load(fileName: file);
  dotenv.env['POSTHOG_ENABLED'] = 'false';
  dotenv.env['CLARITY_ENABLED'] = 'false';
  if (!allowedApiHosts.contains(apiHost) ||
      Env.environment.toLowerCase().contains('prod')) {
    fail(
      'Integration tests run only against ${allowedApiHosts.join(' or ')} '
      '(BASE_API_URL=${Env.apiBaseUrl}, ENVIRONMENT=${Env.environment}).',
    );
  }
}

const _notifications = 'dexterous.com/flutter/local_notifications';
const _messaging = 'plugins.flutter.io/firebase_messaging';
const _permissions = 'flutter.baseflow.com/permissions/methods';

/// Answers the plugins that would show a native prompt or sheet, or leave
/// the app. Audio (just_audio) is deliberately left real: faking its channel
/// breaks its per-player event channels.
void installFakes() {
  final messenger = binding.defaultBinaryMessenger;
  void fake(String channel, Future<Object?>? Function(MethodCall) answer) {
    messenger.setMockMethodCallHandler(MethodChannel(channel), (call) {
      (channelCalls[channel] ??= []).add(call);
      return answer(call);
    });
  }

  fake(_notifications, (call) async {
    switch (call.method) {
      case 'initialize':
      case 'requestPermissions':
        return true;
      case 'checkPermissions':
        return {'isEnabled': true, 'isAlertEnabled': true};
      case 'pendingNotificationRequests':
      case 'getActiveNotifications':
        return <Object>[];
      case 'getNotificationAppLaunchDetails':
        return {'notificationLaunchedApp': false};
      default:
        return null;
    }
  });

  // iOS authorization as firebase_messaging encodes it: 1 = authorized.
  fake(_messaging, (call) async {
    switch (call.method) {
      case 'Messaging#requestPermission':
      case 'Messaging#getNotificationSettings':
        return {
          'authorizationStatus': 1,
          'alert': 1,
          'announcement': 0,
          'badge': 1,
          'carPlay': 0,
          'lockScreen': 1,
          'notificationCenter': 1,
          'showPreviews': 1,
          'sound': 1,
          'criticalAlert': 0,
          'providesAppNotificationSettings': 0,
          'timeSensitive': 0,
        };
      case 'Messaging#getToken':
        return {'token': 'e2e-fcm-token'};
      case 'Messaging#getAPNSToken':
        return {'token': 'e2e-apns-token'};
      default:
        return null;
    }
  });

  // permission_handler: every permission granted, no dialog, and "open
  // settings" does not leave the app. 1 = PermissionStatus.granted,
  // ServiceStatus.enabled.
  fake(_permissions, (call) async {
    switch (call.method) {
      case 'checkPermissionStatus':
      case 'checkServiceStatus':
        return 1;
      case 'requestPermissions':
        return {for (final p in (call.arguments as List)) p: 1};
      case 'shouldShowRequestPermissionRationale':
        return false;
      case 'openAppSettings':
        return true;
      default:
        return null;
    }
  });

  UrlLauncherPlatform.instance = _FakeUrlLauncher();
  SharePlatform.instance = _FakeShare();
}

class _FakeUrlLauncher extends UrlLauncherPlatform {
  @override
  LinkDelegate? get linkDelegate => null;

  @override
  Future<bool> canLaunch(String url) async => true;

  @override
  Future<bool> launch(
    String url, {
    required bool useSafariVC,
    required bool useWebView,
    required bool enableJavaScript,
    required bool enableDomStorage,
    required bool universalLinksOnly,
    required Map<String, String> headers,
    String? webOnlyWindowName,
  }) async {
    launchedUrls.add(url);
    debugPrint('E2E: url not opened: $url');
    return true;
  }

  @override
  Future<bool> launchUrl(String url, LaunchOptions options) async {
    launchedUrls.add(url);
    debugPrint('E2E: url not opened: $url');
    return true;
  }

  @override
  Future<bool> supportsMode(PreferredLaunchMode mode) async => true;

  @override
  Future<bool> supportsCloseForMode(PreferredLaunchMode mode) async => true;

  @override
  Future<void> closeWebView() async {}
}

class _FakeShare extends SharePlatform {
  @override
  Future<ShareResult> share(ShareParams params) async {
    sharedItems.add(params);
    debugPrint('E2E: share sheet not shown: ${params.text ?? params.uri}');
    return const ShareResult('e2e', ShareResultStatus.dismissed);
  }
}

/// A fresh install: no preferences, keychain items or Hive boxes. Runs
/// before initServices so no store is open yet.
Future<void> _wipeLocalData() async {
  final prefs = await SharedPreferences.getInstance();
  await prefs.clear();
  // Both option sets the app uses (session tokens, secure storage).
  for (final storage in const [
    FlutterSecureStorage(),
    FlutterSecureStorage(
      iOptions: IOSOptions(accessibility: KeychainAccessibility.first_unlock),
    ),
  ]) {
    try {
      await storage.deleteAll();
    } catch (e) {
      debugPrint('E2E: could not clear secure storage: $e');
    }
  }
  // Hive.initFlutter() keeps its boxes in the documents directory.
  final docs = await getApplicationDocumentsDirectory();
  for (final f in docs.listSync().whereType<File>()) {
    if (f.path.endsWith('.hive') || f.path.endsWith('.lock')) {
      await f.delete();
    }
  }
}

/// Starts the app as main() does, from a fresh install. Returns the app's
/// provider container (for its router, say).
///
/// With [freshInstall] false, nothing is wiped first. The test runner
/// uninstalls the app after each run, so what is left is what iOS keeps
/// across a delete and reinstall: the Keychain.
Future<ProviderContainer> launchApp(
  WidgetTester tester, {
  bool freshInstall = true,
}) async {
  debugPrint('E2E: launchApp${freshInstall ? '' : ' (data kept)'}');
  installFakes();
  await loadTestEnv();
  if (freshInstall) await _wipeLocalData();
  final container = await app.initServices(reportCrashes: false);
  if (Firebase.apps.isNotEmpty) {
    await FirebaseCrashlytics.instance.setCrashlyticsCollectionEnabled(false);
    // A Firebase user kept in the Keychain by an earlier run.
    await FirebaseAuth.instance.signOut();
  }
  await tester.pumpWidget(app.appRoot(container, key: UniqueKey()));
  debugPrint('E2E: app pumped');
  return container;
}

/// Pumps frames for [seconds] of real time. Used instead of pumpAndSettle,
/// which never settles: the app has looping animations (skeletons, audio).
Future<void> wait(WidgetTester tester, [double seconds = 1]) async {
  final end = DateTime.now().add(
    Duration(milliseconds: (seconds * 1000).round()),
  );
  while (DateTime.now().isBefore(end)) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

/// Pumps until [finder] finds something, or fails after [timeout] seconds.
Future<Finder> waitFor(
  WidgetTester tester,
  Finder finder, {
  double timeout = 15,
  String? reason,
}) async {
  final end = DateTime.now().add(
    Duration(milliseconds: (timeout * 1000).round()),
  );
  while (DateTime.now().isBefore(end)) {
    await tester.pump(const Duration(milliseconds: 100));
    if (finder.evaluate().isNotEmpty) return finder;
  }
  await shot('timeout-${_slug(reason ?? finder.toString())}');
  fail('Timed out after ${timeout}s waiting for ${reason ?? finder}');
}

/// Taps the first hit-testable match of [finder] and pumps a little.
Future<void> tapIt(
  WidgetTester tester,
  Finder finder, {
  double settle = 0.6,
}) async {
  await waitFor(tester, finder, reason: finder.toString(describeSelf: true));
  // Scroll it into view first: off-screen widgets are not hit-testable.
  await tester.ensureVisible(finder.first);
  await tester.pump(const Duration(milliseconds: 300));
  final target = finder.hitTestable();
  await waitFor(
    tester,
    target,
    reason: 'tappable ${finder.toString(describeSelf: true)}',
  );
  await tester.tap(target.first, warnIfMissed: false);
  await wait(tester, settle);
}

Future<void> tapText(WidgetTester tester, String text, {double settle = 0.6}) =>
    tapIt(tester, find.text(text), settle: settle);

/// Scrolls the first Scrollable until [finder] is built, then shows it.
Future<void> scrollTo(
  WidgetTester tester,
  Finder finder, {
  Finder? scrollable,
}) async {
  if (finder.evaluate().isEmpty) {
    await tester.scrollUntilVisible(
      finder,
      250,
      scrollable: scrollable ?? find.byType(Scrollable).first,
      maxScrolls: 40,
    );
  }
  await tester.ensureVisible(finder.first);
  await wait(tester, 0.3);
}

String _slug(String s) {
  final slug = s.replaceAll(RegExp(r'[^A-Za-z0-9]+'), '-').toLowerCase();
  return slug.length > 60 ? slug.substring(0, 60) : slug;
}

/// Asks ci/scripts/e2e.sh to capture the simulator screen now.
/// The script watches the log for SHOT:name lines.
Future<void> shot(String name) async {
  debugPrint('SHOT:${_slug(name)}');
  await Future<void>.delayed(const Duration(milliseconds: 1500));
}
