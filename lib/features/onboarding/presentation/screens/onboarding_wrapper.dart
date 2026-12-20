import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_pecha/core/brand/brand.dart';
import 'package:flutter_pecha/core/config/router/app_routes.dart';
import 'package:flutter_pecha/features/group_profile/domain/entities/group_event.dart';
import 'package:flutter_pecha/features/home/presentation/screens/main_navigation_screen.dart';
import 'package:flutter_pecha/features/onboarding/application/event_tradition_service.dart';
import 'package:flutter_pecha/features/onboarding/application/onboarding_provider.dart';
import 'package:flutter_pecha/features/onboarding/presentation/providers/onboarding_live_events_provider.dart';
import 'package:flutter_pecha/features/onboarding/presentation/providers/onboarding_steps_provider.dart';
import 'package:flutter_pecha/features/onboarding/presentation/providers/tradition_tag_filter_provider.dart';
import 'package:flutter_pecha/features/onboarding/presentation/providers/user_tradition_codes_provider.dart';
import 'package:flutter_pecha/features/onboarding/presentation/screens/onboarding_screen_1.dart';
import 'package:flutter_pecha/features/onboarding/presentation/screens/onboarding_screen_profile.dart';
import 'package:flutter_pecha/features/onboarding/presentation/screens/onboarding_screen_tradition.dart';
import 'package:flutter_pecha/features/onboarding/presentation/screens/onboarding_screen_language.dart';
import 'package:flutter_pecha/features/onboarding/presentation/screens/onboarding_screen_live_events.dart';
import 'package:flutter_pecha/features/onboarding/presentation/utils/onboarding_analytics.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Wrapper for onboarding screens with Riverpod state management.
/// Page order comes from [onboardingStepsProvider]:
///   Welcome → (Profile, phone accounts only) → Language →
///   (Live events, while any are live) → Tradition
/// Picking an event on Live events ends onboarding there; "Maybe later"
/// goes on to Tradition, whose Continue completes onboarding.
class OnboardingWrapper extends ConsumerStatefulWidget {
  const OnboardingWrapper({super.key});

  @override
  ConsumerState<OnboardingWrapper> createState() => _OnboardingWrapperState();
}

class _OnboardingWrapperState extends ConsumerState<OnboardingWrapper> {
  final PageController _pageController = PageController();

  /// Pages never shift under the user: the only change is the live events
  /// page, set when the page before it is left (see [_continueToLiveEvents]).
  late List<OnboardingStep> _steps;

  /// The steps with a progress bar: all but Welcome and the optional live
  /// events page, which the design leaves out of the count.
  late List<OnboardingStep> _progressSteps;

  /// Loads the live events as soon as onboarding opens, and keeps them
  /// loaded for the live events page.
  ProviderSubscription<AsyncValue<List<GroupEvent>>>? _liveEventsSubscription;

  /// Whether the live events page has been decided once; a later decision
  /// (after going back) reloads the list instead of reusing it.
  bool _hasDecidedLiveEvents = false;

  /// How long Continue waits for the live events before moving on without
  /// them.
  static const _liveEventsTimeout = Duration(seconds: 10);

  @override
  void initState() {
    super.initState();
    _setSteps(ref.read(onboardingStepsProvider(false)));
    _liveEventsSubscription = ref.listenManual(
      onboardingLiveEventsProvider,
      (_, _) {},
    );
    final analytics = ref.read(onboardingAnalyticsProvider);
    analytics.onboardingStarted();
    _trackStepViewed(ref.read(onboardingProvider).currentPage);
  }

  @override
  void dispose() {
    _liveEventsSubscription?.close();
    _pageController.dispose();
    super.dispose();
  }

  void _setSteps(List<OnboardingStep> steps) {
    _steps = steps;
    _progressSteps =
        steps
            .where(
              (s) =>
                  s != OnboardingStep.welcome &&
                  s != OnboardingStep.liveEvents,
            )
            .toList();
  }

  /// The page whose Continue decides the live events page: the one just
  /// before its slot, which is right before Tradition. Language, in the
  /// real flow.
  bool _decidesLiveEvents(int page) {
    if (page + 1 >= _steps.length) return false;
    final next = _steps[page + 1];
    return _steps[page] != OnboardingStep.liveEvents &&
        (next == OnboardingStep.liveEvents || next == OnboardingStep.tradition);
  }

  /// Continue from the page before the live events slot. The live events
  /// page comes next when any are live; otherwise it is left out (or taken
  /// out, after going back) and Tradition comes next. Only pages after the
  /// current one change.
  Future<void> _continueToLiveEvents(int page) async {
    if (ref.read(onboardingProvider).currentPage != page) return;
    final events = await _loadLiveEvents();
    if (!mounted || ref.read(onboardingProvider).currentPage != page) return;
    final steps = ref.read(onboardingStepsProvider(events.isNotEmpty));
    if (!listEquals(steps, _steps)) setState(() => _setSteps(steps));
    ref.read(onboardingProvider.notifier).goToNextPage();
  }

  /// The live events, in the content language just picked. A failure or a
  /// slow response reads as none, so the user is never stuck: Tradition
  /// comes next instead. A brand without spaces has no live events page.
  Future<List<GroupEvent>> _loadLiveEvents() async {
    if (!Brand.featureSpaces) return const [];
    try {
      // The first time, reuse the load started when onboarding opened (the
      // provider reloads by itself if the language changed).
      final events =
          _hasDecidedLiveEvents
              ? ref.refresh(onboardingLiveEventsProvider.future)
              : ref.read(onboardingLiveEventsProvider.future);
      _hasDecidedLiveEvents = true;
      return await events.timeout(_liveEventsTimeout);
    } catch (_) {
      return const [];
    }
  }

  void _trackStepViewed(int page) {
    if (page < 0 || page >= _steps.length) return;
    ref
        .read(onboardingAnalyticsProvider)
        .stepViewed(step: _steps[page], stepIndex: page);
  }

  /// Advances only while [page] is still the current page, so a double tap
  /// (or a callback that lands mid-animation) cannot skip the next step.
  VoidCallback _nextFrom(int page) => () {
    if (ref.read(onboardingProvider).currentPage != page) return;
    ref.read(onboardingProvider.notifier).goToNextPage();
  };

  /// Continue from [page]: decides the live events page when [page] is the
  /// one before its slot, and simply advances otherwise.
  Future<void> Function() _continueFrom(int page) => () async {
    if (_decidesLiveEvents(page)) return _continueToLiveEvents(page);
    _nextFrom(page)();
  };

  VoidCallback _previousFrom(int page) => () {
    if (ref.read(onboardingProvider).currentPage != page) return;
    ref.read(onboardingProvider.notifier).goToPreviousPage();
  };

  /// Completes onboarding from [page], the last one (Tradition), and opens
  /// Home. Ignored once [page] is no longer the current page, like
  /// [_nextFrom], so a late tap cannot complete from another page.
  Future<void> Function() _completeFrom(int page) => () async {
    if (ref.read(onboardingProvider).currentPage != page) return;
    final completed =
        await ref.read(onboardingProvider.notifier).submitPreferences();
    if (!mounted || !completed) return;
    context.go(AppRoutes.home);
  };

  /// The user joined [event] on the live events page, which stands in for
  /// Tradition: save its space's tradition as theirs, finish onboarding and
  /// let Home open the event once its own first-launch prompts are done. A
  /// failed tradition save does not stop this; the user then has none saved,
  /// which shows everything, and can pick traditions later.
  Future<bool> _completeWithEvent(GroupEvent event) async {
    // Saved before completing, so Home's first loads see it.
    final saved = await ref
        .read(eventTraditionServiceProvider)
        .saveEventTradition(event);
    if (saved) {
      // Chant lists and the poems feed are narrowed by saved traditions.
      ref.invalidate(traditionTagFilterProvider);
      ref.invalidate(userTraditionCodesProvider);
    }
    if (!mounted) return false;
    // Set first: completing flips auth state, and the router can move to
    // Home before submitPreferences returns.
    final pending = ref.read(pendingOnboardingEventProvider.notifier);
    pending.state = (
      eventId: event.id,
      practiceOnline: onboardingJoinsOnline(event),
    );
    final completed =
        await ref.read(onboardingProvider.notifier).submitPreferences();
    if (!completed) {
      pending.state = null;
      return false;
    }
    if (mounted) context.go(AppRoutes.home);
    return true;
  }

  Widget _buildPage(int page) {
    final step = _steps[page];
    final progressIndex = _progressSteps.indexOf(step);
    final progressCount = _progressSteps.length;
    return switch (step) {
      OnboardingStep.welcome => OnboardingScreen1(onNext: _continueFrom(page)),
      OnboardingStep.profile => OnboardingScreenProfile(
        onNext: _continueFrom(page),
        stepIndex: progressIndex,
        stepCount: progressCount,
      ),
      OnboardingStep.language => OnboardingScreenLanguage(
        onNext: _continueFrom(page),
        stepIndex: progressIndex,
        stepCount: progressCount,
      ),
      OnboardingStep.tradition => OnboardingScreenTradition(
        onNext: _completeFrom(page),
        onBack: _previousFrom(page),
        stepIndex: progressIndex,
        stepCount: progressCount,
      ),
      OnboardingStep.liveEvents => OnboardingScreenLiveEvents(
        onContinue: _nextFrom(page),
        onBack: _previousFrom(page),
        onEventJoined: _completeWithEvent,
      ),
    };
  }

  @override
  Widget build(BuildContext context) {
    final currentPage = ref.watch(
      onboardingProvider.select((state) => state.currentPage),
    );

    ref.listen<int>(onboardingProvider.select((state) => state.currentPage), (
      previous,
      next,
    ) {
      if (previous != next) _trackStepViewed(next);
      if (_pageController.hasClients && previous != next) {
        _pageController.animateToPage(
          next,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeInOut,
        );
      }
    });

    return Scaffold(
      body: Stack(
        children: [
          PageView(
            controller: _pageController,
            physics: const NeverScrollableScrollPhysics(),
            onPageChanged: (int page) {
              if (page != currentPage) {
                if (page > currentPage) {
                  ref.read(onboardingProvider.notifier).goToNextPage();
                } else {
                  ref.read(onboardingProvider.notifier).goToPreviousPage();
                }
              }
            },
            children: [
              for (var page = 0; page < _steps.length; page++) _buildPage(page),
            ],
          ),
        ],
      ),
    );
  }
}
