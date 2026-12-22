import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_pecha/core/brand/brand.dart';
import 'package:flutter_pecha/core/config/locale/locale_notifier.dart';
import 'package:flutter_pecha/core/config/router/app_routes.dart';
import 'package:flutter_pecha/core/deep_linking/onboarding_event_link.dart';
import 'package:flutter_pecha/core/error/error_message_mapper.dart';
import 'package:flutter_pecha/core/error/failures.dart';
import 'package:flutter_pecha/core/extensions/context_ext.dart';
import 'package:flutter_pecha/core/l10n/generated/app_localizations.dart';
import 'package:flutter_pecha/core/network/connectivity_service.dart';
import 'package:flutter_pecha/core/storage/preferences_service.dart';
import 'package:flutter_pecha/core/storage/storage_keys.dart';
import 'package:flutter_pecha/core/utils/app_logger.dart';
import 'package:flutter_pecha/features/auth/domain/failures/login_failure.dart';
import 'package:flutter_pecha/features/auth/presentation/providers/state_providers.dart';
import 'package:flutter_pecha/features/group_profile/domain/entities/group_event.dart';
import 'package:flutter_pecha/features/group_profile/presentation/providers/group_profile_providers.dart';
import 'package:flutter_pecha/features/home/presentation/screens/main_navigation_screen.dart';
import 'package:flutter_pecha/features/onboarding/application/event_join.dart';
import 'package:flutter_pecha/features/onboarding/application/onboarding_provider.dart';
import 'package:flutter_pecha/features/onboarding/application/tradition_selection_provider.dart';
import 'package:flutter_pecha/features/onboarding/domain/onboarding_events.dart';
import 'package:flutter_pecha/features/onboarding/presentation/providers/onboarding_events_provider.dart';
import 'package:flutter_pecha/features/onboarding/presentation/providers/onboarding_steps_provider.dart';
import 'package:flutter_pecha/features/onboarding/presentation/providers/tradition_tag_filter_provider.dart';
import 'package:flutter_pecha/features/onboarding/presentation/providers/user_tradition_codes_provider.dart';
import 'package:flutter_pecha/features/onboarding/presentation/screens/onboarding_screen_guest_name.dart';
import 'package:flutter_pecha/features/onboarding/presentation/screens/onboarding_screen_language.dart';
import 'package:flutter_pecha/features/onboarding/presentation/screens/onboarding_screen_live_events.dart';
import 'package:flutter_pecha/features/onboarding/presentation/screens/onboarding_screen_profile.dart';
import 'package:flutter_pecha/features/onboarding/presentation/screens/onboarding_screen_tradition.dart';
import 'package:flutter_pecha/features/onboarding/presentation/utils/onboarding_analytics.dart';
import 'package:flutter_pecha/features/onboarding/presentation/widgets/onboarding_choice_scaffold.dart';
import 'package:flutter_pecha/features/onboarding/presentation/widgets/onboarding_invite_sheet.dart';
import 'package:fpdart/fpdart.dart' hide State;
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

final _logger = AppLogger('OnboardingWrapper');

/// The first run (page order: [onboardingStepsFor]). Two ways in:
///
/// - **From the store**: Events → Language → Tradition → Name. The event
///   picked sets what is checked on the next two pages; "Maybe later" goes on
///   without one.
/// - **From an event's link** ([onboardingEventLinkProvider]): the same
///   without the list, for the link's event. A link that arrives once
///   onboarding is on screen is offered in a sheet instead.
///
/// Nothing is saved until the last page, which joins the event and its space,
/// saves the choices and opens the event, or Home without one.
class OnboardingWrapper extends ConsumerStatefulWidget {
  const OnboardingWrapper({super.key, this.now = DateTime.now});

  /// The clock events are checked against; tests pass a fixed one.
  final DateTime Function() now;

  @override
  ConsumerState<OnboardingWrapper> createState() => _OnboardingWrapperState();
}

class _OnboardingWrapperState extends ConsumerState<OnboardingWrapper> {
  final _pageController = PageController();
  final _nameController = TextEditingController();
  final List<ProviderSubscription<Object?>> _subscriptions = [];

  late List<OnboardingStep> _steps;
  int _page = 0;

  /// The event the person came for or picked, and once it is loaded, what it
  /// is. Only the id is known while a link's event loads, or when it could
  /// not be loaded; the last page then tries again.
  String? _eventId;
  GroupEvent? _event;

  /// The link's `lang`, when [_eventId] is from a link.
  String? _linkLanguage;

  /// Onboarding opened from a link: there is no list of events.
  bool _cameFromLink = false;
  bool _isLoadingLinkEvent = false;

  /// Only the newest late link is offered.
  int _lateLinks = 0;

  /// The late link whose invitation is on screen, by its number.
  int? _openInvite;

  /// A late link the person has not answered yet: its event is loading, it is
  /// being offered, or it came while the last page was saving. When onboarding
  /// ends first, Home opens it.
  OnboardingEventLink? _unansweredLink;

  /// What is checked on the language page.
  late String _language;

  /// The event the last page has joined, so a retry after a later failure
  /// does not join it again.
  String? _joinedEventId;
  bool _isFinishing = false;

  @override
  void initState() {
    super.initState();
    final link = ref.read(onboardingEventLinkProvider);
    if (link != null) {
      _cameFromLink = true;
      _eventId = link.eventId;
      _linkLanguage = link.language;
      _isLoadingLinkEvent = true;
      unawaited(_loadLinkEvent());
      // Providers cannot change while the tree is being built.
      WidgetsBinding.instance.addPostFrameCallback((_) => _takeLink());
    }
    _language = _preselectedLanguage();
    _steps = _currentSteps();

    _subscriptions.addAll([
      ref.listenManual<OnboardingEventLink?>(onboardingEventLinkProvider, (
        _,
        link,
      ) {
        if (link == null) return;
        // Not while the provider is telling its listeners.
        scheduleMicrotask(() {
          if (mounted && _takeLink() != null) unawaited(_offerLink(link));
        });
      }),
      // Kept loaded for the list, whichever page is on screen.
      ref.listenManual(onboardingEventsProvider, (_, _) {
        // The list goes when there is nothing to list, but never from behind
        // the person: going back to it checks again.
        if (_steps[_page] == OnboardingStep.liveEvents) _updateSteps();
      }),
      // Off-screen pages are disposed; the choice is not.
      ref.listenManual(traditionSelectionProvider, (_, _) {}),
      // Signing in from the first page makes it an account's onboarding.
      ref.listenManual(
        authProvider.select((auth) => auth.hasFullAccount),
        (_, _) => _updateSteps(),
      ),
      // Signing in to an account that has done onboarding ends this one: the
      // router goes Home, which still opens the event the person came for.
      ref.listenManual<bool>(
        authProvider.select((auth) => auth.needsOnboarding),
        (_, needsOnboarding) {
          if (needsOnboarding || _isFinishing) return;
          if (ref.read(authProvider).isLoading) return;
          _setLanding(message: null);
        },
      ),
    ]);

    ref.read(onboardingAnalyticsProvider).onboardingStarted();
    _trackStepViewed();
  }

  @override
  void dispose() {
    for (final subscription in _subscriptions) {
      subscription.close();
    }
    _pageController.dispose();
    _nameController.dispose();
    super.dispose();
  }

  // ── Steps ─────────────────────────────────────────────────────────────────

  List<OnboardingStep> _currentSteps() => onboardingStepsFor(
    showsEvents: Brand.featureSpaces && !_cameFromLink && _mayHaveEvents,
    hasFullAccount: ref.read(authProvider).hasFullAccount,
    signInMethod: SharedPreferencesService.instance.getSync<String>(
      StorageKeys.signInMethod,
    ),
  );

  /// False once the list has loaded and is empty.
  bool get _mayHaveEvents {
    final items = ref.read(onboardingEventsProvider).valueOrNull;
    return items == null || !OnboardingEvents.at(items, widget.now()).isEmpty;
  }

  /// Works the steps out again and keeps the person on the page they are on,
  /// or on [step]. When that is gone (the list of events), the first page.
  void _updateSteps({OnboardingStep? step}) {
    if (!mounted) return;
    final steps = _currentSteps();
    final current = step ?? _steps[_page];
    final index = steps.indexOf(current);
    final page = index == -1 ? 0 : index;
    if (listEquals(steps, _steps) && page == _page) return;
    final changesPage = steps[page] != _steps[_page];
    setState(() {
      _steps = steps;
      _page = page;
    });
    // The pages under the person changed, so there is nothing to animate.
    if (_pageController.hasClients) _pageController.jumpToPage(page);
    if (changesPage) _trackStepViewed();
  }

  void _trackStepViewed() => ref
      .read(onboardingAnalyticsProvider)
      .stepViewed(step: _steps[_page], stepIndex: _page);

  void _goTo(int page) {
    if (page == _page || page < 0 || page >= _steps.length) return;
    FocusScope.of(context).unfocus();
    setState(() => _page = page);
    _trackStepViewed();
    _pageController.animateToPage(
      page,
      duration: const Duration(milliseconds: 300),
      curve: Curves.easeInOut,
    );
  }

  /// Advances only while [page] is still the current page, so a double tap
  /// (or a callback that lands mid-animation) cannot skip the next step.
  VoidCallback _nextFrom(int page) => () {
    if (_page == page) _goTo(page + 1);
  };

  VoidCallback _previousFrom(int page) => () {
    if (_page != page || _isFinishing) return;
    if (_steps[page - 1] == OnboardingStep.liveEvents && !_mayHaveEvents) {
      _updateSteps();
      return;
    }
    _goTo(page - 1);
  };

  // ── The event ─────────────────────────────────────────────────────────────

  String _preselectedLanguage() => preselectedLanguage(
    offered: OnboardingScreenLanguage.offeredCodes,
    phoneLocale: WidgetsBinding.instance.platformDispatcher.locale,
    event: _event,
    linkLanguage: _linkLanguage,
  );

  /// Makes [event] the one onboarding is for, or none, and checks what goes
  /// with it on the next pages.
  void _setEvent(GroupEvent? event, {String? linkLanguage}) {
    setState(() {
      _eventId = event?.id;
      _event = event;
      _linkLanguage = linkLanguage;
      _isLoadingLinkEvent = false;
      _language = _preselectedLanguage();
    });
    final tradition = event?.traditionCode?.trim() ?? '';
    ref.read(traditionSelectionProvider.notifier).preselect({
      if (tradition.isNotEmpty) tradition,
    });
  }

  void _pickEvent(int page, GroupEvent event) {
    if (_page != page) return;
    // Picking the same one again, after going back, keeps what was changed.
    if (event.id != _eventId) _setEvent(event);
    _goTo(page + 1);
  }

  void _continueWithoutEvent(int page) {
    if (_page != page) return;
    if (_eventId != null) _setEvent(null);
    _goTo(page + 1);
  }

  Future<Either<Failure, GroupEvent>> _fetchEvent(String eventId) => ref
      .read(groupProfileRepositoryProvider)
      .getGroupEventInAllLanguages(eventId)
      .timeout(
        onboardingLoadTimeout,
        onTimeout: () => const Left(NetworkFailure('The event took too long')),
      );

  /// Hands the waiting link over, once.
  OnboardingEventLink? _takeLink() {
    if (!mounted) return null;
    final notifier = ref.read(onboardingEventLinkProvider.notifier);
    final link = notifier.state;
    if (link != null) notifier.state = null;
    return link;
  }

  /// Loads the event of the link onboarding opened from. An event that is
  /// gone or over leads to the list of the others.
  Future<void> _loadLinkEvent() async {
    final eventId = _eventId!;
    final result = await _fetchEvent(eventId);
    // Another event was chosen meanwhile, from a later link.
    if (!mounted || _eventId != eventId || _event != null) return;
    result.fold(
      (failure) {
        if (failure is NotFoundFailure) {
          _dropEvent(context.l10n.space_entry_event_missing);
          return;
        }
        // Go on without knowing it: the last page tries again.
        _logger.warning('Could not load event $eventId: ${failure.message}');
        setState(() => _isLoadingLinkEvent = false);
      },
      (event) {
        if (event.isOverAt(widget.now())) {
          _dropEvent(context.l10n.onboarding_event_over);
        } else {
          _setEvent(event, linkLanguage: _linkLanguage);
        }
      },
    );
  }

  /// The event cannot be joined any more: says so, and lets the person choose
  /// another one.
  void _dropEvent(String message) {
    _setEvent(null);
    _cameFromLink = false;
    ref.invalidate(onboardingEventsProvider);
    _updateSteps(step: OnboardingStep.liveEvents);
    _showMessage(message);
  }

  /// A link opened, or handed over by the store, after onboarding started.
  Future<void> _offerLink(OnboardingEventLink link) async {
    if (link.eventId == _eventId) return;
    _unansweredLink = link;
    // Offered when the person has to stay, else opened by Home.
    if (_isFinishing) return;
    final number = ++_lateLinks;
    final result = await _fetchEvent(link.eventId);
    if (!mounted || number != _lateLinks || _isFinishing) return;
    final l10n = context.l10n;
    final event = result.fold((failure) {
      _logger.warning('Could not load ${link.eventId}: ${failure.message}');
      _showMessage(
        failure is NotFoundFailure
            ? l10n.space_entry_event_missing
            : failure is NetworkFailure
            ? l10n.error_offline_message
            : l10n.something_went_wrong,
      );
      return null;
    }, (event) => event);
    final now = widget.now();
    if (event == null || event.isOverAt(now)) {
      _unansweredLink = null;
      if (event != null) _showMessage(l10n.onboarding_event_over);
      return;
    }
    if (_openInvite != null) Navigator.of(context).pop();
    _openInvite = number;
    final joins = await OnboardingInviteSheet.show(
      context,
      event: event,
      title: eventTitleIn(event, ref.read(contentLanguageProvider)),
      isLive: event.isLiveAt(now),
    );
    // A newer link's sheet took this one's place.
    if (!mounted || _openInvite != number) return;
    _openInvite = null;
    if (number == _lateLinks) _unansweredLink = null;
    if (joins != true || _isFinishing) return;
    // Joining also settles a newer link that is still loading.
    _lateLinks++;
    _unansweredLink = null;
    _setEvent(event, linkLanguage: link.language);
    _goTo(_steps.indexOf(OnboardingStep.language));
  }

  // ── The end ───────────────────────────────────────────────────────────────

  void _showMessage(String text) => showOnboardingMessage(context, text);

  /// Saves everything from [page], the last one, and leaves onboarding.
  /// [name]: what a guest typed. When something cannot be saved the person
  /// stays here with a message and can try again; what was saved is not saved
  /// twice.
  Future<void> _finish(int page, {String? name}) async {
    if (_isFinishing || _page != page) return;
    FocusScope.of(context).unfocus();
    setState(() => _isFinishing = true);
    var stays = false;
    try {
      final problem = await _saveAll(name);
      stays = problem != null;
      if (mounted && problem != null) _showMessage(problem);
    } catch (e, stackTrace) {
      stays = true;
      _logger.error('Could not finish onboarding', e, stackTrace);
      if (mounted) _showMessage(context.l10n.something_went_wrong);
    } finally {
      if (mounted) setState(() => _isFinishing = false);
    }
    final link = _unansweredLink;
    if (mounted && stays && link != null) unawaited(_offerLink(link));
  }

  /// Returns what to tell the person when they have to stay, else null.
  Future<String?> _saveAll(String? name) async {
    final l10n = context.l10n;
    if (!await ref.read(connectivityServiceProvider).checkConnectivity()) {
      return l10n.edit_profile_offline;
    }
    if (!mounted) return null;

    final authNotifier = ref.read(authProvider.notifier);
    final noAccount = await authNotifier.ensureGuestAccount();
    if (!mounted) return null;
    if (noAccount != null) {
      if (noAccount.reason == LoginFailureReason.network) {
        return l10n.edit_profile_offline;
      }
      // The backend will not make one now. They still get into the app; the
      // account is made on a later launch.
      _logger.warning('Finishing onboarding without an account: $noAccount');
      _setLanding(message: null);
      await authNotifier.finishOnboardingWithoutAccount();
      if (mounted) context.go(AppRoutes.home);
      return null;
    }

    try {
      await syncAppLanguageToAccount(ref.read, _language);
    } catch (e) {
      _logger.warning('Could not save the language to the account: $e');
      return ErrorMessageMapper.isNetworkError(e)
          ? l10n.edit_profile_offline
          : l10n.something_went_wrong;
    }
    if (!mounted) return null;

    var joined = true;
    if (_eventId != null && _joinedEventId != _eventId) {
      final failure = await _joinEvent();
      if (!mounted) return null;
      switch (failure) {
        case null:
          _joinedEventId = _eventId;
        case NotFoundFailure():
          _dropEvent(l10n.space_entry_event_missing);
          return null;
        case _EventOver():
          _dropEvent(l10n.onboarding_event_over);
          return null;
        case NetworkFailure():
          return l10n.edit_profile_offline;
        default:
          // The event's page opens all the same and has its own buttons.
          _logger.warning('Could not join $_eventId: ${failure.message}');
          joined = false;
      }
    }

    final traditions = ref.read(traditionSelectionProvider.notifier);
    final traditionsSaved = await traditions.submitSelection();
    if (!mounted) return null;
    // Chant lists and the poems feed are narrowed by the saved traditions,
    // even after a partial save, so both are re-resolved either way.
    ref.invalidate(traditionTagFilterProvider);
    ref.invalidate(userTraditionCodesProvider);
    if (!traditionsSaved) return l10n.something_went_wrong;
    // Only a count reaches analytics, never which traditions.
    ref
        .read(onboardingAnalyticsProvider)
        .traditionsChosen(
          count: ref.read(traditionSelectionProvider).selectedCodes.length,
        );

    if (name != null) {
      final problem = await _saveName(name, l10n);
      if (!mounted) return null;
      if (problem != null) return problem;
    }

    // Set first: completing changes the auth state, and the router can move
    // to Home before submitPreferences returns.
    _setLanding(
      message:
          !joined
              ? l10n.onboarding_live_events_join_failed
              : ref.read(authProvider).hasFullAccount
              ? null
              : name == null
              ? l10n.onboarding_joined_as_guest
              : l10n.onboarding_welcome_guest(name),
    );
    final landing = ref.read(pendingOnboardingLandingProvider.notifier);
    final completed =
        await ref.read(onboardingProvider.notifier).submitPreferences();
    if (!completed) {
      landing.state = null;
      return l10n.something_went_wrong;
    }
    if (mounted) context.go(AppRoutes.home);
    return null;
  }

  /// Joins the event and its space. Null once joined.
  Future<Failure?> _joinEvent() async {
    final container = ProviderScope.containerOf(context, listen: false);
    var event = _event;
    if (event == null) {
      final loaded = await _fetchEvent(_eventId!);
      final failure = loaded.getLeft().toNullable();
      if (failure != null) return failure;
      event = loaded.toNullable()!;
    }
    if (event.isOverAt(widget.now())) return const _EventOver();
    final result = await joinEventAndItsSpace(container, event);
    return result.getLeft().toNullable();
  }

  /// Returns what went wrong, or null.
  Future<String?> _saveName(String name, AppLocalizations l10n) async {
    final notifier = ref.read(userProvider.notifier);
    // What else the profile has is sent back with the name, so it has to be
    // there.
    if (ref.read(userProvider).user == null) await notifier.refreshUser();
    if (!mounted) return null;
    final user = ref.read(userProvider).user;
    if (user == null) return l10n.edit_profile_save_failed;
    final error = await notifier.saveProfile(
      displayName: name,
      aboutMe: user.aboutMe,
      avatarUrl: user.avatarUrl,
    );
    if (error == null) return null;
    return ErrorMessageMapper.isNetworkError(error)
        ? l10n.edit_profile_offline
        : l10n.edit_profile_save_failed;
  }

  /// Has Home go on to the event's page, when there is an event. Without one,
  /// to the event of a link the person has not answered yet, which they have
  /// not joined: no message.
  void _setLanding({required String? message}) {
    final eventId = _eventId ?? _unansweredLink?.eventId;
    if (_eventId == null) message = null;
    ref.read(pendingOnboardingLandingProvider.notifier).state =
        eventId != null
            ? (
              location: AppRoutes.groupEventPath(eventId, source: 'onboarding'),
              message: message,
            )
            : null;
  }

  // ── UI ────────────────────────────────────────────────────────────────────

  Widget _buildPage(int page) {
    final stepCount = _steps.length;
    final onBack = page == 0 ? null : _previousFrom(page);
    final isLast = page == stepCount - 1;
    return switch (_steps[page]) {
      OnboardingStep.liveEvents => OnboardingScreenLiveEvents(
        onEventPicked: (event) => _pickEvent(page, event),
        onLater: () => _continueWithoutEvent(page),
        stepIndex: page,
        stepCount: stepCount,
        now: widget.now,
      ),
      OnboardingStep.profile => OnboardingScreenProfile(
        onNext: _nextFrom(page),
        stepIndex: page,
        stepCount: stepCount,
      ),
      OnboardingStep.language => OnboardingScreenLanguage(
        selected: _language,
        onSelect: (code) => setState(() => _language = code),
        onNext: _nextFrom(page),
        onBack: onBack,
        event: _event,
        isLoading: _isLoadingLinkEvent,
        stepIndex: page,
        stepCount: stepCount,
      ),
      OnboardingStep.tradition => OnboardingScreenTradition(
        onNext: isLast ? () => _finish(page) : _nextFrom(page),
        onBack: _previousFrom(page),
        event: _event,
        isSaving: _isFinishing,
        stepIndex: page,
        stepCount: stepCount,
      ),
      OnboardingStep.guestName => OnboardingScreenGuestName(
        controller: _nameController,
        onContinue: (name) => _finish(page, name: name),
        onSkip: () => _finish(page),
        onBack: _previousFrom(page),
        isSaving: _isFinishing,
        stepIndex: page,
        stepCount: stepCount,
      ),
    };
  }

  @override
  Widget build(BuildContext context) {
    // Android's back goes a page back, as the button on the page does.
    return PopScope(
      canPop: _page == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _page > 0) _previousFrom(_page)();
      },
      child: Scaffold(
        body: PageView(
          controller: _pageController,
          physics: const NeverScrollableScrollPhysics(),
          children: [
            for (var page = 0; page < _steps.length; page++) _buildPage(page),
          ],
        ),
      ),
    );
  }
}

/// The event ended while the person was in onboarding.
class _EventOver extends Failure {
  const _EventOver() : super('The event is over');
}
