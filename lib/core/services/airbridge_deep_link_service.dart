import 'package:flutter/foundation.dart';
import 'package:flutter_pecha/core/brand/brand.dart';
import 'package:flutter_pecha/core/analytics/entry_analytics.dart';
import 'package:flutter_pecha/core/config/router/launch_navigation.dart';
import 'package:flutter_pecha/core/deep_linking/deep_link_router.dart';
import 'package:flutter_pecha/core/deep_linking/space_entry_link.dart';
import 'package:flutter_pecha/core/utils/app_logger.dart';
import 'package:go_router/go_router.dart';

class AirbridgeDeepLinkService {
  AirbridgeDeepLinkService._();

  static final _logger = AppLogger('AirbridgeDeepLinkService');
  static GoRouter? _router;
  static Uri? _pendingUri;
  static bool _pendingFromWebLink = false;
  static EntryAnalytics? _analytics;
  static bool Function(SpaceEntryLink link)? _spaceEntryHandler;
  static bool Function(Uri uri, {required bool opensOnlyHome})?
  _onboardingGate;

  static void setRouter(GoRouter router) {
    _router = router;
    final pending = _pendingUri;
    if (pending == null) return;

    _pendingUri = null;
    _dispatch(pending, fromWebLink: _pendingFromWebLink);
  }

  static void setAnalytics(EntryAnalytics analytics) {
    _analytics = analytics;
  }

  /// Handles a space entry link (a space's landing page → its event) before
  /// the event opens. Returns true when the event page should replace the
  /// stack. Set before [setRouter], which dispatches a link stored during
  /// cold start.
  static void setSpaceEntryHandler(bool Function(SpaceEntryLink link) handler) {
    _spaceEntryHandler = handler;
  }

  /// See [DeepLinkRouter.route]. Set before [setRouter] too.
  static void setOnboardingGate(
    bool Function(Uri uri, {required bool opensOnlyHome}) gate,
  ) {
    _onboardingGate = gate;
  }

  /// Opens [url], a link the Airbridge SDK handed over, or stores it until
  /// the router is ready. [fromWebLink]: it came from an Airbridge web link
  /// the OS opened the app with ([openCarriedDeepLink]), not from the SDK.
  static void storePendingDeepLink(String url, {bool fromWebLink = false}) {
    final uri = Uri.tryParse(url);
    if (uri == null) {
      _logger.warning('Ignoring invalid Airbridge deep link: $url');
      return;
    }

    if (_router == null) {
      _pendingUri = uri;
      _pendingFromWebLink = fromWebLink;
      _logger.info('Router not ready, stored Airbridge deep link: $uri');
      return;
    }

    _dispatch(uri, fromWebLink: fromWebLink);
  }

  /// Opens the app link an Airbridge web link (`*.airbridge.io`,
  /// `*.abr.ge`, `join.webuddhist.com`) carries in its `deeplink_url`, as the
  /// OS hands it to the app. The Airbridge SDK gets the same link only after
  /// asking Airbridge's server, which can take long enough on a poor network
  /// that it never arrives; when it does, [_dispatch] skips it as a repeat.
  /// Returns false when [uri] carries no such link.
  static bool openCarriedDeepLink(Uri uri) {
    final carried = carriedDeepLink(uri);
    if (carried == null) return false;
    _logger.info('Opening the deep link an Airbridge web link carries');
    storePendingDeepLink(carried.toString(), fromWebLink: true);
    return true;
  }

  /// The `webuddhist://` link in [uri]'s `deeplink_url`, when [uri] is an
  /// Airbridge web link with one.
  static Uri? carriedDeepLink(Uri uri) {
    final scheme = uri.scheme.toLowerCase();
    if (scheme != 'https' && scheme != 'http') return null;
    if (!DeepLinkRouter.isAirbridgeLink(uri)) return null;
    final raw = uri.queryParameters['deeplink_url'];
    final carried = raw == null ? null : Uri.tryParse(raw);
    if (carried == null || carried.scheme.toLowerCase() != 'webuddhist') {
      return null;
    }
    return carried;
  }

  /// How long after a link opened its copy from the other way in is
  /// skipped: each tap on a web link opens the app with the link, and the
  /// Airbridge SDK hands the same link over again, later, once its server
  /// answers. A tap of its own (the same way in) always opens.
  static const sameLinkWindow = Duration(minutes: 2);

  /// The same link the same way in this soon is one delivery seen twice,
  /// not a second tap.
  static const _sameDeliveryWindow = Duration(seconds: 2);

  @visibleForTesting
  static DateTime Function() clock = DateTime.now;

  /// Links that opened and whose copy from the other way in has not come.
  static final _opened = <_OpenedLink>[];

  @visibleForTesting
  static void resetForTesting() {
    _router = null;
    _pendingUri = null;
    _pendingFromWebLink = false;
    _analytics = null;
    _spaceEntryHandler = null;
    _onboardingGate = null;
    _opened.clear();
    clock = DateTime.now;
  }

  /// Whether [uri] is a copy of a link that just opened, which it then
  /// stands for; otherwise it is recorded as opened.
  static bool _isCopyOfOpenedLink(Uri uri, {required bool fromWebLink}) {
    final key = _sameLinkKey(uri);
    final now = clock();
    _opened.removeWhere((o) => now.difference(o.at) >= sameLinkWindow);
    final copied = _opened.indexWhere(
      (o) =>
          o.key == key &&
          (o.fromWebLink != fromWebLink ||
              now.difference(o.at) < _sameDeliveryWindow),
    );
    if (copied >= 0) {
      if (_opened[copied].fromWebLink != fromWebLink) _opened.removeAt(copied);
      return true;
    }
    _opened.add(_OpenedLink(key, fromWebLink: fromWebLink, at: now));
    return false;
  }

  /// [uri] without the parameters Airbridge adds for its own tracking, so
  /// the web link's copy and the SDK's compare equal.
  static String _sameLinkKey(Uri uri) {
    final params = [
      for (final entry in uri.queryParameters.entries)
        if (!_isTrackingParam(entry.key)) '${entry.key}=${entry.value}',
    ]..sort();
    return '${uri.scheme.toLowerCase()}://${uri.host.toLowerCase()}'
        '${uri.path}?${params.join('&')}';
  }

  static bool _isTrackingParam(String key) =>
      key.startsWith('airbridge') ||
      const {
        'tracking_template_id',
        'ad_type',
        'deeplink_url',
        'https_deeplink',
      }.contains(key);

  static void _dispatch(Uri uri, {required bool fromWebLink}) {
    final router = _router;
    if (router == null) return;

    if (!DeepLinkRouter.isAirbridgeLink(uri)) {
      _logger.debug('Ignoring non-Airbridge deep link callback: $uri');
      return;
    }

    if (_isCopyOfOpenedLink(uri, fromWebLink: fromWebLink)) {
      _logger.debug('Skipping a deep link that just opened: $uri');
      return;
    }

    // The router is registered, and links stored before that dispatched,
    // while the splash is still up; a link dispatched then would be
    // redirected to the splash and lost.
    runWhenOffSplash(router, () {
      final spaceEntry = SpaceEntryLink.fromUri(uri);
      // With spaces off, the router sends the link to Home instead.
      final openAsBase =
          spaceEntry != null &&
          Brand.featureSpaces &&
          (_spaceEntryHandler?.call(spaceEntry) ?? false);
      DeepLinkRouter.route(
        uri,
        router,
        source: 'airbridge',
        analytics: _analytics,
        openAsBase: openAsBase,
        onboardingGate: _onboardingGate,
      );
    });
  }
}

class _OpenedLink {
  const _OpenedLink(this.key, {required this.fromWebLink, required this.at});

  final String key;
  final bool fromWebLink;
  final DateTime at;
}
