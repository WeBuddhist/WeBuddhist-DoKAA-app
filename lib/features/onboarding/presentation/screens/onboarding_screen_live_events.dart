import 'package:flutter/material.dart';
import 'package:flutter_pecha/core/config/locale/locale_notifier.dart';
import 'package:flutter_pecha/core/extensions/context_ext.dart';
import 'package:flutter_pecha/core/widgets/error_state_widget.dart';
import 'package:flutter_pecha/features/auth/presentation/widgets/login_drawer.dart';
import 'package:flutter_pecha/features/group_profile/domain/entities/group_event.dart';
import 'package:flutter_pecha/features/onboarding/domain/onboarding_events.dart';
import 'package:flutter_pecha/features/onboarding/presentation/providers/onboarding_events_provider.dart';
import 'package:flutter_pecha/features/onboarding/presentation/utils/onboarding_analytics.dart';
import 'package:flutter_pecha/features/onboarding/presentation/widgets/onboarding_choice_scaffold.dart';
import 'package:flutter_pecha/features/onboarding/presentation/widgets/onboarding_live_event_card.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// First onboarding screen: the events live now, then those coming up.
/// Tapping one picks it; the event and its space are joined at the end of
/// onboarding. "Maybe later" goes on without one. A small link under it is
/// the way in for someone who already has an account.
class OnboardingScreenLiveEvents extends ConsumerStatefulWidget {
  const OnboardingScreenLiveEvents({
    super.key,
    required this.onEventPicked,
    required this.onLater,
    this.stepIndex = 0,
    this.stepCount = 4,
    this.now = DateTime.now,
  });

  final ValueChanged<GroupEvent> onEventPicked;
  final VoidCallback onLater;

  /// Position in the progress bar; see [OnboardingChoiceScaffold.stepCount].
  final int stepIndex;
  final int stepCount;

  /// The clock events are checked against; tests pass a fixed one.
  final DateTime Function() now;

  @override
  ConsumerState<OnboardingScreenLiveEvents> createState() =>
      _OnboardingScreenLiveEventsState();
}

class _OnboardingScreenLiveEventsState
    extends ConsumerState<OnboardingScreenLiveEvents> {
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    // Events start and end while the app is away.
    _lifecycle = AppLifecycleListener(onResume: _refresh);
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  void _refresh() {
    if (mounted) ref.invalidate(onboardingEventsProvider);
  }

  void _pick(GroupEvent event, OnboardingEvents events) {
    // The row may have been drawn before the event was over.
    if (event.isOverAt(widget.now())) {
      showOnboardingMessage(context, context.l10n.onboarding_event_over);
      setState(() {});
      _refresh();
      return;
    }
    ref
        .read(onboardingAnalyticsProvider)
        .liveEventSelected(
          eventId: event.id,
          position: events.all.indexOf(event),
          count: events.all.length,
        );
    widget.onEventPicked(event);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final loaded = ref.watch(onboardingEventsProvider);
    // Checked again at each build: an event can start or end after the fetch.
    final events = switch (loaded.valueOrNull) {
      final List<GroupEvent> items => OnboardingEvents.at(items, widget.now()),
      null => null,
    };
    final noneLive = events != null && events.live.isEmpty;

    return OnboardingChoiceScaffold(
      stepIndex: widget.stepIndex,
      stepCount: widget.stepCount,
      title:
          noneLive
              ? l10n.onboarding_live_events_coming_up
              : l10n.onboarding_live_events_title,
      subtitle:
          noneLive
              ? l10n.onboarding_live_events_none_live
              : l10n.onboarding_live_events_subtitle,
      continueLabel: l10n.onboarding_live_events_maybe_later,
      onContinue: widget.onLater,
      secondaryAction: OnboardingTextButton(
        prefix: l10n.onboarding_have_account,
        label: l10n.onboarding_log_in,
        onPressed:
            () => LoginDrawer.show(
              context,
              ref,
              feature: 'onboarding',
              offersGuest: false,
            ),
      ),
      options:
          events != null
              ? _buildList(context, events)
              // A retry after a failure shows the spinner again.
              : loaded.isLoading || !loaded.hasError
              ? const Padding(
                padding: EdgeInsets.only(top: 48),
                child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
              )
              : ErrorStateWidget(error: loaded.error!, onRetry: _refresh),
    );
  }

  Widget _buildList(BuildContext context, OnboardingEvents events) {
    final language = ref.watch(contentLanguageProvider);
    List<Widget> cards(List<GroupEvent> items, {required bool isLive}) => [
      // Figma: 16 above the first card, 16 between cards.
      for (final event in items) ...[
        const SizedBox(height: 16),
        OnboardingLiveEventCard(
          key: ValueKey(event.id),
          event: event,
          title: eventTitleIn(event, language),
          isLive: isLive,
          onTap: () => _pick(event, events),
        ),
      ],
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ...cards(events.live, isLive: true),
        if (events.live.isNotEmpty && events.upcoming.isNotEmpty) ...[
          const SizedBox(height: 32),
          Text(
            context.l10n.onboarding_live_events_coming_up,
            strutStyle: context.tibetanStrutStyle(18),
            style: const TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w600,
              height: 22 / 18,
            ),
          ),
          const SizedBox(height: 8),
        ],
        ...cards(events.upcoming, isLive: false),
      ],
    );
  }
}
