import 'package:flutter_dotenv/flutter_dotenv.dart';

/// Environment configuration for the app.
///
/// This class provides type-safe access to environment variables
/// loaded from .env files. Ensure dotenv.load() is called in main()
/// before accessing these values.
class Env {
  Env._();

  /// Analytics keys are optional, so they read an unloaded dotenv (unit
  /// tests, tooling) as "not configured" instead of throwing.
  static Map<String, String> get _optional =>
      dotenv.isInitialized ? dotenv.env : const {};

  /// API base URL for the backend
  static String get apiBaseUrl =>
      dotenv.env['BASE_API_URL'] ??
      (throw Exception('BASE_API_URL not found in environment'));

  /// Library (texts) API base URL. A blank value (an unset CI secret writes
  /// `LIBRARY_API_URL=`) falls back to the default instead of an empty base.
  ///
  /// A path (`/library`) is resolved against the page's own address: the web
  /// app calls the library through its Cloudflare proxy
  /// (`functions/library/[[path]].js`), which adds the key server-side.
  static String get libraryApiUrl {
    final url =
        _nonEmpty('LIBRARY_API_URL') ?? 'https://library.webuddhist.com';
    return url.startsWith('/') ? Uri.base.resolve(url).toString() : url;
  }

  /// Sent as `X-API-Key` on every library call; prod rejects calls without it.
  /// Not set in the web build: its proxy adds the key.
  static String? get libraryApiKey => _nonEmpty('LIBRARY_API_KEY');

  /// Library tag that marks the texts listed as chants. Null when unset; the
  /// chant list then reports a load error rather than failing to build (the
  /// same datasource also serves the user's collections).
  static String? get libraryChantsTagId => _nonEmpty('LIBRARY_CHANTS_TAG_ID');

  /// LocationIQ key for venue search; address search is hidden when unset.
  static String? get locationIqToken =>
      dotenv.isInitialized ? _nonEmpty('LOCATIONIQ_TOKEN') : null;

  /// Speech-to-text worker host (no path) for voice prayer requests. The
  /// mic is hidden when unset.
  static String? get sttApiUrl =>
      dotenv.isInitialized ? _nonEmpty('STT_API_URL') : null;

  /// Shows the Learn tab (short videos and carousels from spaces) in the
  /// bottom nav. Off unless `LEARN_TAB_ENABLED=true`. CI builds set it per
  /// server in `ci/scripts/create_env_files.sh`: off everywhere for now
  /// (testing and prod until a bug in the tab is solved, dev because its API
  /// has no reel routes).
  static bool get learnTabEnabled =>
      dotenv.isInitialized &&
      (_nonEmpty('LEARN_TAB_ENABLED')?.toLowerCase() == 'true');

  /// Optional base URL for the Learn tab's reel routes, in the same shape as
  /// `BASE_API_URL` (ending in `/api/v1`). Set it to the local reels mock
  /// (`tool/reels_mock`, e.g. `http://localhost:8790/api/v1`) to build the
  /// tab before the backend ships the routes; unset, reels use the main API.
  static String? get reelsApiBaseUrl =>
      dotenv.isInitialized ? _nonEmpty('REELS_API_BASE_URL') : null;

  static String? _nonEmpty(String key) {
    final value = dotenv.env[key]?.trim();
    return value == null || value.isEmpty ? null : value;
  }

  /// Whether the app is running in debug mode
  static bool get isDebug => dotenv.env['ENVIRONMENT'] != 'production';

  /// Current environment (dev, staging, prod)
  static String get environment => dotenv.env['ENVIRONMENT'] ?? 'development';

  /// API timeout duration
  static Duration get apiTimeout => const Duration(seconds: 30);

  /// Cache TTL for static content
  static Duration get cacheTTL => const Duration(hours: 24);

  /// Cache TTL for user-specific content
  static Duration get userCacheTTL => const Duration(hours: 1);

  /// Maximum number of items to cache per type
  static int get maxCacheItems => 50;

  /// Enable verbose logging
  static bool get enableVerboseLogging => isDebug;

  /// PostHog project API key (optional — analytics disabled when absent)
  static String? get posthogApiKey => _optional['POSTHOG_API_KEY'];

  /// PostHog ingest host
  static String get posthogHost =>
      _optional['POSTHOG_HOST'] ?? 'https://us.i.posthog.com';

  /// Whether PostHog analytics is enabled for this build
  static bool get posthogEnabled {
    final String? enabledFlag = _optional['POSTHOG_ENABLED'];
    if (enabledFlag != null && enabledFlag.isNotEmpty) {
      return enabledFlag.toLowerCase() == 'true';
    }
    final String? apiKey = posthogApiKey;
    return apiKey != null && apiKey.isNotEmpty;
  }

  /// Microsoft Clarity project ID (optional — Clarity disabled when absent)
  static String? get clarityProjectId => _optional['CLARITY_PROJECT_ID'];

  /// Whether Clarity session recording and heatmaps are enabled for this build
  static bool get clarityEnabled {
    final String? enabledFlag = _optional['CLARITY_ENABLED'];
    if (enabledFlag != null && enabledFlag.isNotEmpty) {
      return enabledFlag.toLowerCase() == 'true';
    }
    final String? projectId = clarityProjectId;
    return projectId != null && projectId.isNotEmpty;
  }

  /// Normalized flavor label for analytics super properties
  static String get appFlavor {
    final String env = environment.toLowerCase();
    if (env.contains('prod')) {
      return 'prod';
    }
    if (env.contains('stag')) {
      return 'staging';
    }
    return 'dev';
  }
}
