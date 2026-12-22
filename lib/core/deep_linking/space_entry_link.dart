import 'package:flutter_pecha/core/config/router/app_routes.dart';
import 'package:flutter_pecha/core/constants/app_config.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// A link from a practice space's web landing page into one of its events
/// (#1274). The pamphlet's QR code opens the landing page, whose "Get the
/// app" button is an Airbridge (deferred) link that carries:
///
/// `webuddhist://events/{eventId}?space={spaceId}&lang={code}`
///
/// `space` is what tells it apart from the plain event link the website's
/// live event button uses (`webuddhist://events/{eventId}`): only a link that
/// names the space makes the user a member of it and joins them to the
/// event. `lang` is the language picked on the landing page; it is optional.
class SpaceEntryLink {
  const SpaceEntryLink({
    required this.eventId,
    required this.spaceId,
    this.language,
  });

  final String eventId;
  final String spaceId;

  /// Content language code picked on the landing page, spelled as the app
  /// spells it (`bo`, `zh-Hans`). Null when the link has none, or one the
  /// app does not know: the user's language is then left as it is.
  final String? language;

  /// The event page this link opens.
  String get location => AppRoutes.groupEventPath(
    Uri.encodeComponent(eventId),
    source: 'deep_link',
  );

  /// Reads [uri], or returns null when it is not a space entry link.
  static SpaceEntryLink? fromUri(Uri uri) {
    if (uri.scheme.toLowerCase() != 'webuddhist' ||
        uri.host.toLowerCase() != 'events') {
      return null;
    }
    final segments = uri.pathSegments.where((s) => s.isNotEmpty).toList();
    if (segments.isEmpty) return null;
    final spaceId = _param(uri, 'space');
    if (spaceId == null) return null;
    return SpaceEntryLink(
      eventId: segments.first,
      spaceId: spaceId,
      language: languageOf(_param(uri, 'lang')),
    );
  }

  /// [code] as one of the app's languages, matched without regard to case
  /// or `_` for `-` (`BO`, `zh_hans`), or null when it is none of them.
  static String? languageOf(String? code) {
    if (code == null) return null;
    final wanted = code.trim().replaceAll('_', '-').toLowerCase();
    for (final known in _languages) {
      if (known.toLowerCase() == wanted) return known;
    }
    return null;
  }

  static final _languages = [
    ...AppConfig.supportedLanguages,
    AppConfig.tibetanAdaptationLanguageCode,
    AppConfig.tibetanTransliterationLanguageCode,
  ];

  static String? _param(Uri uri, String key) {
    final value = uri.queryParameters[key]?.trim();
    return value == null || value.isEmpty ? null : value;
  }

  @override
  bool operator ==(Object other) =>
      other is SpaceEntryLink &&
      other.eventId == eventId &&
      other.spaceId == spaceId &&
      other.language == language;

  @override
  int get hashCode => Object.hash(eventId, spaceId, language);

  @override
  String toString() =>
      'SpaceEntryLink(event: $eventId, space: $spaceId, lang: $language)';
}

/// The space entry link waiting for its setup: the user is signed out (the
/// event page is open with the sign-in prompt) or is being set up after that. While it is set, the route guard lets the user stay on the event page
/// instead of sending them to login or onboarding.
final pendingSpaceEntryProvider = StateProvider<SpaceEntryLink?>((ref) => null);

/// The event a space entry link has just made the user part of. Its page,
/// when it is the one in front, takes them on to the live session (#1274:
/// they land with the live session on top), and clears this.
final spaceEntryJoinedProvider = StateProvider<String?>((ref) => null);
