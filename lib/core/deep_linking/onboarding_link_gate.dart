import 'package:flutter_pecha/core/config/router/app_routes.dart';
import 'package:flutter_pecha/core/config/router/pending_route_provider.dart';
import 'package:flutter_pecha/core/deep_linking/onboarding_event_link.dart';
import 'package:flutter_pecha/features/auth/presentation/providers/state_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Keeps links that arrive before someone has done onboarding: an event link
/// for onboarding to start from, any other to open once it is done.
class OnboardingLinkGate {
  const OnboardingLinkGate(this._read);

  final T Function<T>(ProviderListenable<T> provider) _read;

  /// Returns true when [uri], which would open [location], is kept.
  bool keep(Uri uri, String location) {
    if (!_read(authProvider).needsOnboarding) return false;
    final event = OnboardingEventLink.fromUri(uri);
    if (event != null) {
      _read(onboardingEventLinkProvider.notifier).state = event;
    } else if (location != AppRoutes.home) {
      _read(pendingRouteProvider.notifier).state = location;
    }
    return true;
  }
}
