import 'package:flutter_pecha/core/deep_linking/onboarding_event_link.dart';
import 'package:flutter_pecha/features/auth/presentation/providers/state_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The last link, other than an event's, opened before onboarding was done.
/// Home opens it once onboarding has ended, unless that led to an event. The
/// link itself is kept, not its location, which cannot say which plan, reel,
/// tab or part of a text it is for.
final linkKeptForAfterOnboardingProvider = StateProvider<Uri?>((ref) => null);

/// Keeps links that arrive before someone has done onboarding: an event link
/// for onboarding to start from, any other to open once it is done.
class OnboardingLinkGate {
  const OnboardingLinkGate(this._read);

  final T Function<T>(ProviderListenable<T> provider) _read;

  /// Returns true when [uri] is kept, or when it would only open Home
  /// ([opensOnlyHome]), where onboarding ends anyway.
  bool keep(Uri uri, {required bool opensOnlyHome}) {
    if (!_read(authProvider).needsOnboarding) return false;
    final event = OnboardingEventLink.fromUri(uri);
    if (event != null) {
      _read(onboardingEventLinkProvider.notifier).state = event;
    } else if (!opensOnlyHome) {
      _read(linkKeptForAfterOnboardingProvider.notifier).state = uri;
    }
    return true;
  }
}
