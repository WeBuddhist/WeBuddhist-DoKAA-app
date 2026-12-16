import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollDirection;
import 'package:flutter_pecha/core/config/locale/locale_notifier.dart';
import 'package:flutter_pecha/core/config/router/app_routes.dart';
import 'package:flutter_pecha/core/constants/app_assets.dart';
import 'package:flutter_pecha/core/error/failures.dart';
import 'package:flutter_pecha/core/extensions/context_ext.dart';
import 'package:flutter_pecha/core/widgets/responsive_cover_image.dart';
import 'package:flutter_pecha/core/widgets/slide_away_header.dart';
import 'package:flutter_pecha/features/group_profile/domain/entities/group_event.dart';
import 'package:flutter_pecha/features/group_profile/presentation/providers/group_profile_providers.dart';
import 'package:flutter_pecha/features/group_profile/presentation/utils/group_event_analytics.dart';
import 'package:flutter_pecha/features/group_profile/presentation/utils/group_event_live_utils.dart';
import 'package:flutter_pecha/features/group_profile/presentation/widgets/group_event_live_player.dart';
import 'package:flutter_pecha/features/group_profile/presentation/widgets/group_event_live_tabs.dart';
import 'package:flutter_pecha/features/group_profile/presentation/widgets/group_event_live_toggles.dart';
import 'package:flutter_pecha/features/group_profile/presentation/widgets/group_event_replays_menu.dart';
import 'package:flutter_pecha/features/plans/data/models/plan_video_model.dart';
import 'package:flutter_pecha/features/plans/presentation/utils/event_replays.dart';
import 'package:flutter_pecha/features/plans/presentation/widgets/plan_navigation/plan_embedded_host.dart';
import 'package:flutter_pecha/features/plans/presentation/widgets/plan_navigation/plan_embedded_panel.dart';
import 'package:flutter_pecha/features/reader/data/models/navigation_context.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

/// What the event page hands the online collection screen.
class GroupEventCollectionLiveArgs {
  const GroupEventCollectionLiveArgs({
    required this.event,
    required this.navigationContext,
  });

  final GroupEvent event;

  /// Opens on the collection item the reader starts with.
  final NavigationContext navigationContext;
}

enum _LiveStatus { loading, live, none, failed }

/// An online attendee's view of a collection event: the stream pinned on
/// top, the collection's reader below it. It is the plan event layout with
/// no days or task list: the reader opens straight away and closing it
/// leaves the screen.
class GroupEventCollectionLiveScreen extends ConsumerStatefulWidget {
  const GroupEventCollectionLiveScreen({super.key, required this.args});

  final GroupEventCollectionLiveArgs args;

  @override
  ConsumerState<GroupEventCollectionLiveScreen> createState() =>
      _GroupEventCollectionLiveScreenState();
}

class _GroupEventCollectionLiveScreenState
    extends ConsumerState<GroupEventCollectionLiveScreen> {
  final _embedded = PlanEmbeddedController();

  /// The language the viewer wants: the content language, until they pick
  /// one. Kept apart from [_liveLanguage] so a move to another language lasts
  /// only while the event does not stream in this one.
  late String _preferredLanguage;

  /// The language the stream is shown in, settled on each build.
  late String _liveLanguage;

  /// Languages the event streams in, as last known; null until then.
  List<String>? _streamLanguages;
  bool _liveAudioOnly = false;
  bool _leaving = false;

  /// YouTube ids of the streams seen live, by language. They keep the page
  /// live and stay out of the Replays menu.
  final Map<String, String> _liveStreams = {};

  /// Recording picked from the Replays menu; null plays the live stream.
  EventReplay? _replay;

  /// The slim top row, slid away while the content under the stream
  /// scrolls down (#1378, design G).
  bool _barHidden = false;

  /// Whether the prayer panel was open when [_barHidden] was last set. A
  /// new view brings the row back, since it may not scroll at all.
  bool? _barView;

  /// Height of the slim top row (#1378, design F).
  static const double _barHeight = 40;

  GroupEvent get _event => widget.args.event;

  @override
  void initState() {
    super.initState();
    _preferredLanguage = GroupEventLiveUtils.initialLanguage(
      ref.read(contentLanguageProvider),
    );
    _liveLanguage = _preferredLanguage;
    final navigationContext = widget.args.navigationContext;
    final item = navigationContext.currentItem;
    if (item != null) {
      // Closing the reader (its close button, or Finish on the last chant)
      // ends the visit: there is no list to return to here.
      unawaited(
        _embedded.open<void>(item, navigationContext).then((_) => _leave()),
      );
    }
    _embedded.addListener(_onEmbeddedChanged);
    if (item == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _leave());
    }
  }

  @override
  void dispose() {
    _embedded.removeListener(_onEmbeddedChanged);
    _embedded.dispose();
    super.dispose();
  }

  void _onEmbeddedChanged() {
    if (mounted) setState(() {});
  }

  void _leave() {
    if (!mounted || _leaving) return;
    _leaving = true;
    if (context.canPop()) {
      context.pop();
    } else {
      context.go(AppRoutes.home);
    }
  }

  /// A commentary / versions panel forces audio; the user's choice returns
  /// once it closes.
  bool get _audioOnly => _liveAudioOnly || _embedded.isPanelOpen;

  /// Audio mode slides the top chrome away on scroll-down; video stays pinned.
  bool get _chromeVisible => !(_audioOnly && _embedded.isContentScrollingDown);

  /// Slides the slim top row away while what is under the stream scrolls
  /// down, and back on the way up or at the top.
  bool _onUserScroll(UserScrollNotification notification) {
    if (notification.metrics.axis != Axis.vertical) return false;
    // A drag down the list starts at its top, so 'reverse' hides even
    // there; only coming to rest back at the top brings the row back.
    final atTop =
        notification.metrics.pixels <= notification.metrics.minScrollExtent;
    final next = switch (notification.direction) {
      ScrollDirection.reverse => true,
      ScrollDirection.forward => false,
      ScrollDirection.idle => _barHidden && !atTop,
    };
    if (next != _barHidden) setState(() => _barHidden = next);
    return false;
  }

  GroupEventLanguageKey get _liveKey =>
      (eventId: _event.id, language: _liveLanguage);

  /// The event as last fetched in the stream language, or the one the event
  /// page passed in until then.
  GroupEvent _liveEvent({bool listen = true}) {
    final provider = groupEventInLanguageProvider(_liveKey);
    final async = listen ? ref.watch(provider) : ref.read(provider);
    return async.valueOrNull?.fold((_) => null, (event) => event) ?? _event;
  }

  /// Languages streaming now, for the dots in the language menu.
  Set<String> _liveLanguages() {
    final event = ref
        .watch(groupEventAllLanguagesProvider(_event.id))
        .valueOrNull
        ?.fold((_) => null, (event) => event);
    return GroupEventLiveUtils.menuLiveLanguages(
      event,
      DateTime.now(),
      _liveStreams.keys,
    );
  }

  /// Same rules as the plan event page: sticky per language once a stream
  /// was seen, and only a successful answer with no stream ends it.
  _LiveStatus _liveStatus() {
    _settleLanguage();
    final eventAsync = ref.watch(groupEventInLanguageProvider(_liveKey));
    final either = eventAsync.valueOrNull;
    if (either == null) {
      if (_liveStreams.isNotEmpty) return _LiveStatus.live;
      return eventAsync.hasError ? _LiveStatus.failed : _LiveStatus.loading;
    }
    final status = either.fold(
      (failure) =>
          failure is NotFoundFailure ? _LiveStatus.none : _LiveStatus.failed,
      (event) {
        final videoId = GroupEventLiveUtils.videoIdOf(event);
        if (videoId == null) return _LiveStatus.none;
        if (_liveStreams.isEmpty &&
            GroupEventLiveUtils.hasEnded(event, DateTime.now())) {
          return _LiveStatus.none;
        }
        _liveStreams[_liveLanguage] = videoId;
        return _LiveStatus.live;
      },
    );
    if (status == _LiveStatus.none) _liveStreams.remove(_liveLanguage);
    // A stream seen under a language the event does not have was the
    // backend's English fallback, or its link is gone: nothing asks in that
    // language again, so it would keep the page live for good.
    final languages = _streamLanguages;
    if (languages != null && status != _LiveStatus.failed) {
      _liveStreams.removeWhere(
        (code, _) => code != _liveLanguage && !languages.contains(code),
      );
    }
    if (_liveStreams.isNotEmpty) return _LiveStatus.live;
    // No stream in this language, but another may have one: wait for the list
    // rather than start a recording in its place.
    if (status == _LiveStatus.none && languages == null && _languagesLoading) {
      return _LiveStatus.loading;
    }
    return status;
  }

  /// Whether the event's languages are being asked for, as opposed to having
  /// failed.
  bool get _languagesLoading =>
      ref.watch(groupEventStreamLanguagesProvider(_event.id)).isLoading;

  /// Settles [_liveLanguage] on a language the event streams in. Runs on
  /// every build, whether or not a stream was found: the backend falls back
  /// to English only, so an event without English has no stream in any other
  /// missing language. A failed refresh keeps the languages last known.
  void _settleLanguage() {
    _streamLanguages =
        ref.watch(groupEventStreamLanguagesProvider(_event.id)).valueOrNull ??
        _streamLanguages;
    _liveLanguage = GroupEventLiveUtils.pickLanguage(
      _streamLanguages ?? const [],
      _preferredLanguage,
    );
  }

  bool _knowsStream(_LiveStatus live) =>
      live != _LiveStatus.loading && live != _LiveStatus.failed;

  /// A collection has no days, so its recordings are the event's own
  /// YouTube links, minus the streams that are live right now.
  List<EventReplay> _replays(GroupEvent event) {
    final videos = [
      for (final link in event.youtube)
        if (link.url.trim().isNotEmpty)
          PlanVideoModel(
            id: link.id,
            url: link.url.trim(),
            videoId: '',
            title: link.label,
            displayOrder: link.displayOrder,
          ),
    ];
    return EventReplays.of(
      videos,
      dayNumber: 1,
      excludeVideoIds: _liveStreams.values,
    );
  }

  void _openReplay(EventReplay replay) {
    setState(() => _replay = replay);
    ref
        .read(groupEventAnalyticsProvider)
        .eventReplayOpened(
          eventId: _event.id,
          groupId: _event.groupId,
          dayNumber: replay.dayNumber,
          session: replay.session,
          videoId: replay.videoId,
        );
  }

  @override
  Widget build(BuildContext context) {
    final live = _liveStatus();
    final event = _liveEvent();
    final replays = _knowsStream(live)
        ? _replays(event)
        : const <EventReplay>[];
    // Once the stream is over, the first recording plays in its place, as
    // on a plan's day; before the start the countdown keeps the slot.
    final start = event.startDate;
    final hasBegun = start == null || !DateTime.now().isBefore(start);
    final autoReplay =
        live == _LiveStatus.none && replays.isNotEmpty && hasBegun
        ? replays.first
        : null;
    final replay = _replay ?? autoReplay;
    final panelOpen = ref.watch(eventPrayerPanelOpenProvider);
    if (panelOpen != _barView) {
      _barView = panelOpen;
      _barHidden = false;
    }

    return PopScope(
      canPop: !_embedded.isOpen,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _embedded.close();
      },
      child: Scaffold(
        body: PlanEmbeddedScope(
          controller: _embedded,
          child: SafeArea(
            bottom: false,
            child: NotificationListener<UserScrollNotification>(
              onNotification: _onUserScroll,
              child: Column(
                children: [
                  // The slim icon row slides away on its own; the stream
                  // stays.
                  SlideAwayHeader(
                    visible: _chromeVisible && !_barHidden,
                    child: Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: _buildAppBar(
                        live: live,
                        replays: replays,
                        replay: replay,
                      ),
                    ),
                  ),
                  // Stays mounted while hidden so the live player keeps
                  // playing.
                  SlideAwayHeader(
                    visible: _chromeVisible,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _buildHeader(event, live: live, replay: replay),
                        if (_replay != null && live == _LiveStatus.live)
                          Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 12,
                            ),
                            child: Align(
                              alignment: AlignmentDirectional.centerStart,
                              child: GroupEventBackToLivePill(
                                onTap: () => setState(() => _replay = null),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: event.chatEnabled
                        // Prayer requests fill the space under the stream;
                        // closed, the text takes it. The reader stays
                        // mounted: it keeps its place, and closing it still
                        // leaves the screen.
                        ? GroupEventPrayerPanel(
                            eventId: event.id,
                            count: event.prayerRequestCount,
                            belowLabel: context.l10n.event_live_tab_text,
                            belowHint:
                                context.l10n.event_prayer_panel_hint_text,
                            source: 'collection_live_tab',
                            below: PlanEmbeddedPanel(controller: _embedded),
                          )
                        : PlanEmbeddedPanel(controller: _embedded),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// The reader's own header carries prayer requests, so this bar holds
  /// only the Replays menu and the player toggles.
  AppBar _buildAppBar({
    required _LiveStatus live,
    required List<EventReplay> replays,
    required EventReplay? replay,
  }) {
    final isLive = live == _LiveStatus.live;
    final languages = _streamLanguages ?? const <String>[];
    final showsPlayer = isLive || replay != null;
    final backButton = IconButton(
      icon: const Icon(AppAssets.arrowLeft),
      tooltip: context.l10n.back,
      onPressed: _embedded.isOpen ? _embedded.close : _leave,
    );
    final replaysMenu = _knowsStream(live)
        ? GroupEventReplaysMenu(
            replays: replays,
            selected: replay,
            onSelected: _openReplay,
          )
        : null;
    if (showsPlayer) {
      // The video / audio switch is centered, so a language name of another
      // width does not move it.
      return AppBar(
        primary: false,
        toolbarHeight: _barHeight,
        automaticallyImplyLeading: false,
        titleSpacing: 0,
        title: GroupEventLiveBar(
          height: _barHeight,
          start: [
            SizedBox(width: kToolbarHeight, child: backButton),
            if (replaysMenu != null) replaysMenu,
          ],
          toggle: GroupEventMediaToggle(
            audioOnly: _audioOnly,
            onChanged: (audioOnly) =>
                setState(() => _liveAudioOnly = audioOnly),
          ),
          end: isLive && languages.length > 1
              ? GroupEventLanguageDropdown(
                  language: _liveLanguage,
                  languages: languages,
                  liveLanguages: _liveLanguages(),
                  onChanged: (language) =>
                      setState(() => _preferredLanguage = language),
                )
              : null,
        ),
        elevation: 0,
      );
    }
    return AppBar(
      primary: false,
      toolbarHeight: _barHeight,
      centerTitle: false,
      titleSpacing: 0,
      leading: backButton,
      title: replaysMenu,
      elevation: 0,
    );
  }

  Widget _buildHeader(
    GroupEvent event, {
    required _LiveStatus live,
    required EventReplay? replay,
  }) {
    return GroupEventLiveHeader(
      eventId: event.id,
      language: _liveLanguage,
      audioOnly: _audioOnly,
      fallbackTitle: event.title,
      showsStream: live != _LiveStatus.none,
      replay: replay == null
          ? null
          : GroupEventReplay(
              videoId: replay.videoId,
              title: EventReplays.label(
                context.l10n,
                Localizations.localeOf(context).languageCode,
                replay,
              ),
            ),
      notStartedBackground: ResponsiveCoverImage(
        image: event.image,
        fit: BoxFit.cover,
      ),
    );
  }
}
