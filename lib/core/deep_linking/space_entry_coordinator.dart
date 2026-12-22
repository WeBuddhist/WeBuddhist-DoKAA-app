import 'dart:async';

import 'package:flutter_pecha/core/config/locale/content_language_analytics.dart';
import 'package:flutter/material.dart';
import 'package:flutter_pecha/core/config/locale/locale_notifier.dart';
import 'package:flutter_pecha/core/config/router/app_router.dart';
import 'package:flutter_pecha/core/config/router/app_routes.dart';
import 'package:flutter_pecha/core/deep_linking/space_entry_link.dart';
import 'package:flutter_pecha/core/error/failures.dart';
import 'package:flutter_pecha/core/extensions/context_ext.dart';
import 'package:flutter_pecha/core/utils/app_logger.dart';
import 'package:flutter_pecha/features/auth/presentation/providers/state_providers.dart';
import 'package:flutter_pecha/features/auth/presentation/state/auth_state.dart';
import 'package:flutter_pecha/features/group_profile/domain/entities/group_event.dart';
import 'package:flutter_pecha/features/group_profile/presentation/providers/group_profile_providers.dart';
import 'package:flutter_pecha/features/onboarding/application/event_join.dart';
import 'package:flutter_pecha/features/onboarding/application/event_tradition_service.dart';
import 'package:flutter_pecha/features/onboarding/application/onboarding_provider.dart';
import 'package:flutter_pecha/features/onboarding/presentation/providers/tradition_tag_filter_provider.dart';
import 'package:flutter_pecha/features/onboarding/presentation/providers/user_tradition_codes_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

/// Takes a user who followed a space entry link (#1274: pamphlet QR → the
/// space's landing page → "Get the app") to the event and makes them part of
/// it:
///
/// - **New to the app** (a first launch, or anyone who has not done
///   onboarding): nothing here. Onboarding takes the link
///   (`OnboardingEventLink`), starts from its event and joins it at the end.
/// - **Signed out** (their account's session ended): the link's language is
///   applied and the event page opens with the sign-in prompt over it. The
///   rest waits for that. Signing in with a new account then skips
///   onboarding: the event is joined and its space's tradition saved, which
///   stand in for it.
/// - **Returning guest**: the event and its space are joined and the space's
///   tradition is added to theirs. A guest without an account is first asked
///   for their name, which makes them one.
/// - **Returning account**: the event and its space are joined if they are
///   not already. Language and traditions stay as they are.
///
/// A link to an event the backend does not have (deleted, or another
/// server's) changes nothing: onboarding is not marked done, and the user
/// leaves its event page for Home (or onboarding) with a message. When the
/// event cannot be loaded or joined, or its tradition saved, onboarding is
/// not marked done either: a new account goes through it as usual.
class SpaceEntryCoordinator {
  SpaceEntryCoordinator(this._container);

  final ProviderContainer _container;
  final _logger = AppLogger('SpaceEntryCoordinator');
  ProviderSubscription<AuthState>? _authSubscription;
  bool _settingUp = false;

  /// The pending link came to someone who already used the app (a guest),
  /// not a new user: their language stays and they do not skip onboarding.
  bool _pendingReturning = false;

  /// Starts following sign-in, which finishes a link opened signed out.
  void attach() {
    _authSubscription ??= _container.listen<AuthState>(
      authProvider,
      (_, next) => _onAuthChanged(next),
    );
  }

  void dispose() {
    _authSubscription?.close();
    _authSubscription = null;
  }

  /// Called when [link] arrives, before its event page opens. Returns true
  /// when the event page should replace the stack, so that the route guard
  /// sees the event page itself and keeps the user there.
  bool prepare(SpaceEntryLink link) {
    final auth = _container.read(authProvider);
    _logger.info(
      'Space entry $link (signed in: ${auth.isLoggedIn}, '
      'guest: ${auth.isGuest}, guest account: ${auth.isGuestAccount}, '
      'onboarded: ${auth.hasCompletedOnboarding})',
    );

    // Someone who has not done onboarding goes through it, starting from the
    // link's event (see `OnboardingEventLink`), which it joins at the end.
    if (auth.needsOnboarding) return false;

    if (!auth.isLoggedIn) {
      _setPending(link, returning: false);
      final language = link.language;
      if (language != null) unawaited(_applyLanguage(language));
      return true;
    }

    if (auth.isGuest) {
      // The event page asks for their name, which gives them an account.
      _setPending(link, returning: true);
      return false;
    }

    if (auth.isGuestAccount) {
      unawaited(_run(link, _Setup.returningGuest));
      return false;
    }

    unawaited(_run(link, _Setup.returningAccount));
    return false;
  }

  SpaceEntryLink? get _pending => _container.read(pendingSpaceEntryProvider);

  void _setPending(SpaceEntryLink? link, {bool returning = false}) {
    _pendingReturning = returning;
    _container.read(pendingSpaceEntryProvider.notifier).state = link;
  }

  void _onAuthChanged(AuthState auth) {
    final link = _pending;
    if (link == null || _settingUp || auth.isLoading || auth.isSigningIn) {
      return;
    }

    if (auth.isGuest) {
      // Still a guest without an account: the name prompt is up, or was
      // closed. Someone signed out who went on as such a guest (offline)
      // drops the link instead.
      if (!_pendingReturning) _finish();
      return;
    }
    if (!auth.isLoggedIn) return;

    if (auth.isGuestAccount) {
      unawaited(
        _run(
          link,
          _pendingReturning ? _Setup.returningGuest : _Setup.newUser,
          finishesPending: true,
        ),
      );
      return;
    }

    switch (auth.hasCompletedOnboarding) {
      case false:
        unawaited(
          _run(
            link,
            // A guest who used the app keeps the language they chose.
            _pendingReturning ? _Setup.newAccountOfGuest : _Setup.newUser,
            finishesPending: true,
          ),
        );
      case true:
        unawaited(_run(link, _Setup.returningAccount, finishesPending: true));
      case null:
        // Waits for the status; AuthNotifier retries and notifies again.
        break;
    }
  }

  /// Joins the event and its space, and does what [setup] adds to that.
  /// [finishesPending]: the pending link (and the route guard's exception
  /// for it) is dropped when this is done, unless a newer link came in
  /// meanwhile: that one is set up next.
  Future<void> _run(
    SpaceEntryLink link,
    _Setup setup, {
    bool finishesPending = false,
  }) async {
    if (finishesPending) {
      // The run under way takes up the newer link when it ends.
      if (_settingUp) return;
      _settingUp = true;
    }
    var eventMissing = false;
    String? landedEventId;
    try {
      final language = link.language;
      // First, so the event loads in it.
      if (setup.appliesLanguage && language != null) {
        await _applyLanguage(language);
      }

      final (:event, :missing) = await _loadEvent(link);
      eventMissing = missing;
      var setUp = false;
      if (event != null) {
        final joined = await _join(event);
        final traditionSaved =
            !setup.savesTradition || await _saveTradition(event);
        setUp = joined && traditionSaved;
      }

      // Onboarding is marked done only once the event stands in for it:
      // joined, and its tradition saved. Otherwise the guard sends a new
      // account through onboarding as usual once the link is dropped,
      // where language, traditions and events can be chosen again.
      var onboarded = true;
      if (setup.completesOnboarding) {
        if (!setUp) {
          _logger.warning('Space entry set-up incomplete for $link');
        } else if (!await _container
            .read(onboardingProvider.notifier)
            .submitPreferences()) {
          onboarded = false;
          _logger.warning('Could not finish onboarding for $link');
        }
      }
      // Not when onboarding is still to do: the guard takes them there.
      if (setUp && onboarded) landedEventId = event?.id;
    } catch (e, stackTrace) {
      _logger.error(
        'Space entry ${setup.name} failed for $link',
        e,
        stackTrace,
      );
    } finally {
      if (finishesPending) {
        _settingUp = false;
        final next = _pending;
        if (next != null && next != link) {
          // A second link came while this one was set up: it is not
          // dropped, but set up for whoever the user is now.
          _onAuthChanged(_container.read(authProvider));
        } else {
          _finish(eventMissing: eventMissing);
        }
      }
      if (landedEventId != null) {
        _container.read(spaceEntryJoinedProvider.notifier).state =
            landedEventId;
      }
    }
  }

  /// Saves the space's tradition as one of the user's. The backend adds it
  /// to those they follow and never replaces them. True when it is saved,
  /// or when the space has no tradition to save.
  Future<bool> _saveTradition(GroupEvent event) async {
    final code = event.traditionCode?.trim();
    if (code == null || code.isEmpty) return true;
    final saved = await _container
        .read(eventTraditionServiceProvider)
        .saveEventTradition(event);
    if (saved) {
      // Chant lists and the poems feed are narrowed by saved traditions.
      _container.invalidate(traditionTagFilterProvider);
      _container.invalidate(userTraditionCodesProvider);
    }
    return saved;
  }

  /// The link's event, or null when it could not be loaded. [missing]: the
  /// backend has no such event, as opposed to a failure worth a retry.
  Future<({GroupEvent? event, bool missing})> _loadEvent(
    SpaceEntryLink link,
  ) async {
    final result = await _container
        .read(groupProfileRepositoryProvider)
        .getGroupEventDetail(
          link.eventId,
          language: _container.read(contentLanguageProvider),
        );
    return result.fold(
      (failure) {
        _logger.warning(
          'Could not load event ${link.eventId}: '
          '${failure.message}',
        );
        return (event: null, missing: failure is NotFoundFailure);
      },
      (event) {
        if (event.groupId.isNotEmpty && event.groupId != link.spaceId) {
          _logger.warning(
            'Event ${event.id} belongs to space ${event.groupId}, '
            'not ${link.spaceId}; joining its own space',
          );
        }
        return (event: event, missing: false);
      },
    );
  }

  /// True once the user attends [event].
  Future<bool> _join(GroupEvent event) async {
    final result = await joinEventAndItsSpace(_container, event);
    return result.fold((failure) {
      _logger.warning('Could not join event ${event.id}: ${failure.message}');
      return false;
    }, (_) => true);
  }

  Future<void> _applyLanguage(String code) async {
    try {
      await applyAppLanguage(
        _container.read,
        code,
        source: ContentLanguageSource.deepLink,
      );
    } catch (e, stackTrace) {
      _logger.error('Could not apply language $code', e, stackTrace);
    }
  }

  /// Drops the link and lets the router apply its usual rules again. With
  /// [eventMissing], the event page it opened cannot load, so the user is
  /// taken to Home, which the route guard turns into onboarding for an
  /// account that has not done it.
  void _finish({bool eventMissing = false}) {
    if (_pending == null) return;
    _setPending(null);
    final context = rootNavigatorKey.currentContext;
    if (eventMissing && context != null) {
      leaveMissingSpaceEntryEvent(context, AppRoutes.home);
      return;
    }
    _container.read(appRouterProvider).refresh();
  }
}

/// Leaves the event page of a space entry link whose event the backend does
/// not have, for [location], and says why.
void leaveMissingSpaceEntryEvent(BuildContext context, String location) {
  ScaffoldMessenger.maybeOf(context)?.showSnackBar(
    SnackBar(content: Text(context.l10n.space_entry_event_missing)),
  );
  GoRouter.of(context).go(location);
}

/// What a space entry link does besides joining the event and its space.
enum _Setup {
  /// A new account or guest: stands in for onboarding.
  newUser(
    appliesLanguage: true,
    savesTradition: true,
    completesOnboarding: true,
  ),

  /// A guest who used the app before: the space's tradition is added.
  returningGuest(savesTradition: true),

  /// A guest without an account who used the app, then signed in with a new
  /// account: as [newUser], but their language stays.
  newAccountOfGuest(savesTradition: true, completesOnboarding: true),

  /// Signed in before: nothing else changes.
  returningAccount();

  const _Setup({
    this.appliesLanguage = false,
    this.savesTradition = false,
    this.completesOnboarding = false,
  });

  final bool appliesLanguage;
  final bool savesTradition;
  final bool completesOnboarding;
}
