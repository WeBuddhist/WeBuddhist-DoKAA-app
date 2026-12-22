import 'package:flutter_pecha/core/deep_linking/deep_link_router.dart';
import 'package:flutter_pecha/core/deep_linking/space_entry_link.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// A link to an event that someone opened before they did onboarding: the one
/// that brought them to the app, or one opened meanwhile. Onboarding starts
/// from that event and ends on its page, where the person is joined to it.
///
/// Both kinds of event link count: with a space (`SpaceEntryLink`) and
/// without.
class OnboardingEventLink {
  const OnboardingEventLink({required this.eventId, this.language});

  final String eventId;

  /// The language the link names (`lang`), spelled as the app spells it.
  final String? language;

  /// Reads `webuddhist://events/{id}` and `https://webuddhist.com/open/
  /// events/{id}`, or returns null for any other link.
  static OnboardingEventLink? fromUri(Uri uri) {
    final segments = uri.pathSegments.where((s) => s.isNotEmpty).toList();
    final String? eventId;
    if (uri.scheme.toLowerCase() == 'webuddhist') {
      eventId =
          uri.host.toLowerCase() == 'events' ? segments.firstOrNull : null;
    } else if (DeepLinkRouter.isFirstPartyAppLink(uri)) {
      eventId =
          segments.length >= 3 && segments[1] == 'events' ? segments[2] : null;
    } else {
      eventId = null;
    }
    if (eventId == null) return null;
    return OnboardingEventLink(
      eventId: eventId,
      language: SpaceEntryLink.languageOf(uri.queryParameters['lang']),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is OnboardingEventLink &&
      other.eventId == eventId &&
      other.language == language;

  @override
  int get hashCode => Object.hash(eventId, language);

  @override
  String toString() => 'OnboardingEventLink(event: $eventId, lang: $language)';
}

/// The event link waiting for onboarding, which takes it and clears this.
final onboardingEventLinkProvider = StateProvider<OnboardingEventLink?>(
  (ref) => null,
);
