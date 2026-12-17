import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_pecha/core/analytics/clarity/clarity.dart';
import 'package:flutter_pecha/core/analytics/share_analytics.dart';
import 'package:flutter_pecha/core/config/router/app_routes.dart';
import 'package:flutter_pecha/core/constants/app_assets.dart';
import 'package:flutter_pecha/core/deep_linking/deep_link_url_builder.dart';
import 'package:flutter_pecha/core/services/share_url/share_url_service.dart';
import 'package:flutter_pecha/core/extensions/context_ext.dart';
import 'package:flutter_pecha/core/utils/url_opener.dart';
import 'package:flutter_pecha/features/auth/presentation/widgets/login_drawer.dart';
import 'package:flutter_pecha/features/connect/presentation/screens/discover_groups_screen.dart';
import 'package:flutter_pecha/features/group_chat/presentation/utils/chat_report_reason.dart';
import 'package:flutter_pecha/features/group_chat/presentation/widgets/group_chat_report_sheet.dart';
import 'package:flutter_pecha/features/group_profile/presentation/utils/group_analytics.dart';
import 'package:flutter_pecha/features/learn/domain/entities/reel.dart';
import 'package:flutter_pecha/features/learn/presentation/providers/reel_actions.dart';
import 'package:flutter_pecha/features/learn/presentation/providers/reel_events.dart';
import 'package:flutter_pecha/features/learn/presentation/providers/reels_providers.dart';
import 'package:flutter_pecha/features/learn/presentation/providers/space_reels_providers.dart';
import 'package:flutter_pecha/features/learn/presentation/utils/learn_analytics.dart';
import 'package:flutter_pecha/features/learn/presentation/widgets/learn_style.dart';
import 'package:flutter_pecha/features/learn/presentation/widgets/reel_carousel_page.dart';
import 'package:flutter_pecha/features/learn/presentation/widgets/reel_chrome.dart';
import 'package:flutter_pecha/features/learn/presentation/widgets/reel_comments_sheet.dart';
import 'package:flutter_pecha/features/learn/presentation/widgets/reel_description_panel.dart';
import 'package:flutter_pecha/features/learn/presentation/widgets/reel_more_sheet.dart';
import 'package:flutter_pecha/features/learn/presentation/widgets/reel_video_page.dart';
import 'package:flutter_pecha/features/learn/presentation/widgets/space_reel_feed.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:share_plus/share_plus.dart';

/// The Learn tab: a full-screen vertical feed of short videos and image
/// carousels from practice spaces, with Following and For you feeds (Figma
/// "Learn feed — Watch").
///
/// With [space], it shows that space's reels instead, opened from its
/// profile's Learn grid: the same pages and actions, a back button in place
/// of the feed tabs.
class LearnScreen extends ConsumerStatefulWidget {
  const LearnScreen({super.key, this.space});

  final SpaceReelsArgs? space;

  @override
  ConsumerState<LearnScreen> createState() => _LearnScreenState();
}

class _LearnScreenState extends ConsumerState<LearnScreen>
    with WidgetsBindingObserver {
  /// This Learn visit, for PostHog (`learn_feed_opened` / `_closed`).
  late final LearnFeedSession _session = LearnFeedSession(
    ref.read(learnAnalyticsProvider),
  );

  /// The first visit of this screen takes its entry from how it was opened;
  /// a visit after a background or a covering page is a resume.
  bool _openedBefore = false;
  bool _inBackground = false;

  /// The feed's event queue, whose view events the visit counts.
  ReelEventsQueue? _events;

  LearnSurface get _surface =>
      widget.space != null
          ? LearnSurface.spaceReels
          : LearnSurface.ofTab(ref.read(reelFeedTabProvider));

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.paused:
      case AppLifecycleState.hidden:
        _inBackground = true;
        _session.close(LearnExit.appBackground);
      case AppLifecycleState.resumed:
        _inBackground = false;
        if (mounted) setState(() {});
      case AppLifecycleState.inactive:
      case AppLifecycleState.detached:
        break;
    }
  }

  /// Opens a visit while the feed shows and closes it when something covers
  /// it. Runs after the frame, from the same `visible` that plays video.
  void _syncSession(bool visible) {
    if (!mounted || _inBackground) return;
    if (visible && !_session.isOpen) {
      final LearnEntry entry;
      if (widget.space != null) {
        entry = _openedBefore ? LearnEntry.resume : LearnEntry.profileGrid;
      } else {
        // A reel's link that came while no visit was open (the app in the
        // background, a page over the feed) labels the next visit, even
        // after a first one (WeBuddhist-app#1396).
        final pending = ref.read(learnEntryProvider);
        if (pending != null) {
          ref.read(learnEntryProvider.notifier).state = null;
        }
        entry = pending ?? (_openedBefore ? LearnEntry.resume : LearnEntry.tab);
      }
      _openedBefore = true;
      _session.open(_surface, entry);
    } else if (!visible && _session.isOpen) {
      _session.close(LearnExit.covered);
    }
  }

  /// The feed changed: a tap on the tabs, or a reel's link opening For you
  /// (WeBuddhist-app#1396). Each feed is its own visit. The old feed's reel
  /// ends as its widget goes, during the next frame, so its visit closes
  /// after it.
  void _onFeedChanged(ReelFeedTab from, ReelFeedTab to) {
    final fromLink = ref.read(learnEntryProvider) == LearnEntry.deepLink;
    _learnAnalytics.tabSwitched(
      from: from,
      to: to,
      trigger: fromLink ? LearnSwitchTrigger.deepLink : LearnSwitchTrigger.tap,
    );
    // With no visit open, the next one opens on the new feed.
    if (!_session.isOpen) return;
    _session.beginSwitch();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _session.completeSwitch(
        LearnSurface.ofTab(to),
        entry: fromLink ? LearnEntry.deepLink : LearnEntry.tabSwitch,
      );
    });
  }

  void _watchEvents(ReelEventsQueue queue) {
    if (identical(queue, _events)) return;
    _events?.removeListener(_session.onReelEvent);
    _events = queue;
    queue.addListener(_session.onReelEvent);
  }

  LearnAnalytics get _learnAnalytics => ref.read(learnAnalyticsProvider);
  /// One of the feed's own sheets is open. Video keeps playing under those;
  /// anything else covering the tab (a pushed page, the sign-in sheet)
  /// pauses it.
  bool _sheetOpen = false;

  /// Something opened from one of those sheets (the sign-in drawer) covers
  /// it, so playback pauses after all.
  bool _sheetCovered = false;

  /// A reel's description panel is open: the feed doesn't page, the reel
  /// loops instead of moving on, and the feed tabs step aside.
  bool _descriptionOpen = false;

  void _onDescriptionChanged(bool open) {
    if (mounted && open != _descriptionOpen) {
      setState(() => _descriptionOpen = open);
    }
  }

  /// Clean view (pinched in): only the media and the nav show. It stays on
  /// from reel to reel; leaving the tab disposes this screen, which turns it
  /// off.
  bool _cleanView = false;

  void _setCleanView(bool clean) {
    if (mounted && clean != _cleanView) setState(() => _cleanView = clean);
  }

  /// The space viewer's pager is on a reel, not on its "loading more" or
  /// Retry page.
  bool _spaceOnReel = true;

  void _onSpaceReelChanged(bool onReel) {
    if (mounted && onReel != _spaceOnReel) {
      setState(() => _spaceOnReel = onReel);
    }
  }

  /// The feed shows its pager of reels (not a spinner, an empty or error
  /// message).
  static bool _hasReels(ReelFeedState feed) =>
      feed.hasLoaded && feed.reels.isNotEmpty;

  /// The pager is on a reel, not on its "loading more" page.
  static bool _onReel(ReelFeedState feed) =>
      _hasReels(feed) &&
      (feed.currentIndex < feed.reels.length || !feed.hasMore);

  void _onSheetCovered(bool covered) {
    if (mounted && covered != _sheetCovered) {
      setState(() => _sheetCovered = covered);
    }
  }

  /// The root-navigator route that hosts the tab shell. Space pages and
  /// other full-screen routes open on the root navigator, above the shell,
  /// so the shell's own route stays current under them; this one doesn't.
  ModalRoute<Object?>? _shellHost;
  GoRouterDelegate? _router;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final shell = Navigator.maybeOf(context);
    final host = shell == null ? null : ModalRoute.of(shell.context);
    if (!identical(host, _shellHost)) {
      _shellHost?.secondaryAnimation?.removeStatusListener(_onCoverChange);
      _shellHost = host;
      host?.secondaryAnimation?.addStatusListener(_onCoverChange);
    }
    final router = GoRouter.maybeOf(context)?.routerDelegate;
    if (!identical(router, _router)) {
      _router?.removeListener(_onRouteChange);
      _router = router;
      router?.addListener(_onRouteChange);
    }
  }

  void _onCoverChange(AnimationStatus _) => _onRouteChange();

  void _onRouteChange() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _events?.removeListener(_session.onReelEvent);
    _session.close(LearnExit.left);
    _shellHost?.secondaryAnimation?.removeStatusListener(_onCoverChange);
    _router?.removeListener(_onRouteChange);
    super.dispose();
  }

  bool get _signedIn => ref.read(reelViewerSignedInProvider);

  /// Asks a guest to sign in; true when already signed in.
  bool _requireSignIn(String feature) {
    if (_signedIn) return true;
    LoginDrawer.show(context, ref, feature: 'learn_$feature');
    return false;
  }

  void _failed() {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(context.l10n.learn_action_failed)));
  }

  Future<T?> _withSheet<T>(Future<T?> Function() show) async {
    setState(() => _sheetOpen = true);
    try {
      return await show();
    } finally {
      if (mounted) {
        setState(() {
          _sheetOpen = false;
          _sheetCovered = false;
        });
      }
    }
  }

  ReelActions get _actions => ref.read(reelActionsProvider);

  late final ReelHandlers _handlers = ReelHandlers(
    onToggleLike: (reel) async {
      if (!_requireSignIn('like')) return;
      final actions = _actions;
      // A tap while a request is out is ignored, so it isn't counted.
      final counts = !actions.likePending(reel.id);
      final liked = !reel.viewer.liked;
      final surface = _surface;
      // Read before the request: the screen may be gone when it returns.
      final analytics = _learnAnalytics;
      if (!await actions.toggleLike(reel)) return _failed();
      if (counts) analytics.liked(reel, liked: liked, surface: surface);
    },
    onDoubleTapLike: (reel) {
      if (!_requireSignIn('like')) return false;
      final actions = _actions;
      // Already liked: nothing is sent, so nothing is counted.
      final counts = !reel.viewer.liked && !actions.likePending(reel.id);
      final analytics = _learnAnalytics;
      final surface = _surface;
      actions.like(reel).then((ok) {
        if (!ok) return _failed();
        if (counts) {
          analytics.liked(
            reel,
            liked: true,
            surface: surface,
            method: ReelLikeMethod.doubleTap,
          );
        }
      });
      return true;
    },
    onComments:
        (reel) => _withSheet(
          () => showReelComments(context, reel, onCovered: _onSheetCovered),
        ),
    onToggleSave: (reel) async {
      if (!_requireSignIn('save')) return;
      final actions = _actions;
      final counts = !actions.savePending(reel.id);
      final saved = !reel.viewer.saved;
      final surface = _surface;
      // Read before the request: the screen may be gone when it returns.
      final analytics = _learnAnalytics;
      if (!await actions.toggleSave(reel)) return _failed();
      if (counts) analytics.saved(reel, saved: saved, surface: surface);
    },
    onShare: _share,
    onMore: _more,
    onOpenSpace: (reel) {
      // Opened from that space's profile: go back to it.
      if (widget.space?.spaceId == reel.space.id) {
        Navigator.of(context).maybePop();
        return;
      }
      context.push(
        AppRoutes.groupProfilePath(
          reel.space.id,
          source: GroupViewSource.learn,
          justWatchedReelId: reel.id,
        ),
      );
    },
    onJoin: (reel) async {
      if (!_requireSignIn('join')) return;
      final groupAnalytics = ref.read(groupAnalyticsProvider);
      if (!await _actions.joinSpace(reel.space)) return _failed();
      // The same event as a join from a space's page; `via` says Learn.
      groupAnalytics.groupFollowed(
        groupId: reel.space.id,
        groupType: null,
        via: GroupViewSource.learn,
      );
    },
    onFullTeaching: (reel) async {
      final teaching = reel.fullTeaching;
      if (teaching == null) return;
      if (!await openLink(_fullTeachingLink(teaching))) _failed();
    },
  );

  /// A web link as it is. A plan or a text as the app's own link to it, so
  /// it opens on top of the feed the way a plan or text linked from a post
  /// does: the plan's preview, or the reader.
  static String _fullTeachingLink(ReelFullTeaching teaching) {
    final target = teaching.targetId ?? '';
    return switch (teaching.type) {
      ReelFullTeachingType.url => teaching.url ?? '',
      ReelFullTeachingType.plan =>
        DeepLinkUrlBuilder.planLink(planId: target).toString(),
      ReelFullTeachingType.text =>
        DeepLinkUrlBuilder.readerLink(textId: target).toString(),
    };
  }

  /// Shared the way a post is: a short link that opens the reel in the app
  /// (For you, starting at it), counted only once the share sheet says it
  /// was used. Needs no sign-in, like the app's other shares.
  Future<void> _share(Reel reel) async {
    final actions = _actions;
    final shareAnalytics = ref.read(shareAnalyticsProvider);
    final url = await resolveShareUrlRef(
      ref,
      DeepLinkUrlBuilder.reelLink(reelId: reel.id).toString(),
    );
    if (!mounted) return;
    final caption = reel.caption.trim();
    final result = await SharePlus.instance.share(
      ShareParams(text: caption.isEmpty ? url : '$caption\n\n$url'),
    );
    if (ShareAnalytics.wasUsed(result)) {
      actions.recordShare(reel, channel: result.raw);
      // PostHog's one share event, as every other share in the app.
      shareAnalytics.contentShared(
        surface: ShareSurface.reel,
        targetId: reel.id,
        format: 'link',
        groupId: reel.space.id,
      );
    }
  }

  Future<void> _more(Reel reel) async {
    final choice = await _withSheet(() => showReelMoreSheet(context));
    if (!mounted || choice == null) return;
    switch (choice) {
      case ReelMoreChoice.notInterested:
        if (!_requireSignIn('not_interested')) return;
        final undo = await _actions.markNotInterested(reel);
        if (!mounted) return;
        if (undo == null) return _failed();
        final l10n = context.l10n;
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text(l10n.learn_not_interested_done),
              duration: const Duration(seconds: 5),
              action: SnackBarAction(label: l10n.learn_undo, onPressed: undo),
            ),
          );
      case ReelMoreChoice.report:
        if (!_requireSignIn('report')) return;
        final submission = await _withSheet(() => showChatReportSheet(context));
        if (!mounted || submission == null) return;
        final l10n = context.l10n;
        final sent = await _actions.report(
          reel,
          reason: chatReportReasonWireValue(submission.reason),
          note: chatReportDescription(
            submission.reason,
            note: submission.note,
            offTopicLabel: l10n.group_chat_report_reason_off_topic,
          ),
        );
        if (!mounted) return;
        if (!sent) return _failed();
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text(l10n.learn_report_sent)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final tab = ref.watch(reelFeedTabProvider);
    final signedIn = ref.watch(reelViewerSignedInProvider);
    // Something pushed over the tab (a space page, the sign-in sheet) pauses
    // playback; the feed's own sheets don't. A page on the root navigator
    // covers the whole shell, so it pauses even with one of those open.
    final hostCovered = !(_shellHost?.isCurrent ?? true);
    final onScreen = ModalRoute.isCurrentOf(context) ?? true;
    final visible =
        !hostCovered && (onScreen || (_sheetOpen && !_sheetCovered));
    _watchEvents(ref.watch(reelEventsQueueProvider));
    // A reel's link opened while this feed had its visit open: this screen
    // handles it (a feed switch takes it as its entry, in _onFeedChanged),
    // so it must not label a later visit. With no visit open (the app in
    // the background, a page over the feed) it is kept for the next one, in
    // _syncSession. A space's reels leave it alone.
    if (widget.space == null) {
      ref.listen<LearnEntry?>(learnEntryProvider, (_, next) {
        if (next == null) return;
        Future.microtask(() {
          if (mounted && _session.isOpen) {
            ref.read(learnEntryProvider.notifier).state = null;
          }
        });
      });
      // Every feed change, a tap or a reel's link, goes through here.
      ref.listen<ReelFeedTab>(reelFeedTabProvider, (previous, next) {
        if (previous != null && previous != next) {
          _onFeedChanged(previous, next);
        }
      });
    }
    WidgetsBinding.instance.addPostFrameCallback((_) => _syncSession(visible));

    // Clean view hides the tabs, and only a reel has the button that leaves
    // it, so it applies only while a reel is on screen. With no reels to
    // show (signing in reloaded an empty feed, an error) it turns off.
    final space = widget.space;
    final guestFollowing =
        space == null && tab == ReelFeedTab.following && !signedIn;
    final bool hasReels;
    final bool onReel;
    if (space != null) {
      final spaceReels = spaceReelsProvider(space.spaceId);
      hasReels = ref.watch(
        spaceReels.select((s) => s.hasLoaded && s.reels.isNotEmpty),
      );
      onReel = hasReels && _spaceOnReel;
    } else {
      hasReels =
          !guestFollowing && ref.watch(reelFeedProvider(tab).select(_hasReels));
      onReel = hasReels && ref.watch(reelFeedProvider(tab).select(_onReel));
    }
    final clean = _cleanView && onReel;
    if (_cleanView && !hasReels) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _setCleanView(false));
    }

    final Widget body;
    if (space != null) {
      // No nav bar under it: keep the chrome above the home indicator.
      body = Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom),
        child: SpaceReelFeed(
          args: space,
          visible: visible,
          holdAdvance: _sheetOpen || _descriptionOpen,
          lockPaging: _descriptionOpen,
          handlers: _handlers,
          cleanView: clean,
          onCleanViewChanged: _setCleanView,
          onReelChanged: _onSpaceReelChanged,
        ),
      );
    } else if (guestFollowing) {
      body = _Message(
        icon: AppAssets.connectUnselected,
        title: context.l10n.learn_following_guest_title,
        body: context.l10n.learn_following_guest_body,
        action: context.l10n.learn_sign_in,
        onAction:
            () => LoginDrawer.show(context, ref, feature: 'learn_following'),
      );
    } else {
      body = _ReelFeed(
        key: ValueKey(tab),
        tab: tab,
        visible: visible,
        holdAdvance: _sheetOpen || _descriptionOpen,
        lockPaging: _descriptionOpen,
        handlers: _handlers,
        cleanView: clean,
        onCleanViewChanged: _setCleanView,
      );
    }

    // Session replay never shows the feed: what someone watches here can say
    // what they believe (WeBuddhist-app#1344).
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: ClarityMask(
        child: Scaffold(
        backgroundColor: LearnStyle.background,
        body: Stack(
          fit: StackFit.expand,
          children: [
            ReelDescriptionHost(onChanged: _onDescriptionChanged, child: body),
            if (space != null)
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: SafeArea(
                  bottom: false,
                  child: IgnorePointer(
                    ignoring: clean || _descriptionOpen,
                    child: AnimatedOpacity(
                      opacity: clean || _descriptionOpen ? 0 : 1,
                      duration: LearnMotion.of(context)(
                        clean || _descriptionOpen
                            ? LearnMotion.leave
                            : LearnMotion.appear,
                      ),
                      child: const SpaceReelsBackBar(),
                    ),
                  ),
                ),
              ),
            if (space == null)
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: SafeArea(
                  bottom: false,
                  child: IgnorePointer(
                    ignoring: clean || _descriptionOpen,
                    child: AnimatedOpacity(
                      opacity: clean || _descriptionOpen ? 0 : 1,
                      duration: LearnMotion.of(context)(
                        clean || _descriptionOpen
                            ? LearnMotion.leave
                            : LearnMotion.appear,
                      ),
                      child: _FeedTabs(
                        selected: tab,
                        // Analytics follow the feed's change, in
                        // _onFeedChanged, as for a reel's link.
                        onSelect: (t) =>
                            ref.read(reelFeedTabProvider.notifier).state = t,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
      ),
    );
  }
}

/// Figma "Learn / Top bar": Following and For you, centred, 20pt apart, a
/// 20×2pt bar under the selected one. No search for now.
class _FeedTabs extends StatelessWidget {
  const _FeedTabs({required this.selected, required this.onSelect});

  final ReelFeedTab selected;
  final ValueChanged<ReelFeedTab> onSelect;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final motion = LearnMotion.of(context);
    Widget item(ReelFeedTab tab, String label) {
      final isSelected = tab == selected;
      return Semantics(
        button: true,
        selected: isSelected,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => onSelect(tab),
          child: Padding(
            // 10pt each side: the 20pt gap, and a 44pt tall target.
            padding: const EdgeInsets.fromLTRB(10, 8, 10, 6),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  label,
                  style: LearnStyle.tab(context, selected: isSelected),
                ),
                const SizedBox(height: 4),
                AnimatedContainer(
                  duration: motion(LearnMotion.press),
                  width: 20,
                  height: 2,
                  decoration: BoxDecoration(
                    color: isSelected ? Colors.white : Colors.transparent,
                    borderRadius: BorderRadius.circular(1),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return SizedBox(
      height: ReelChrome.topBarHeight,
      child: Center(
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            item(ReelFeedTab.following, l10n.learn_tab_following),
            item(ReelFeedTab.forYou, l10n.learn_tab_for_you),
          ],
        ),
      ),
    );
  }
}

/// One feed: a vertical pager of reels that loads the next page when three
/// are left and keeps the reel on screen when you come back to the tab.
class _ReelFeed extends ConsumerStatefulWidget {
  const _ReelFeed({
    super.key,
    required this.tab,
    required this.visible,
    required this.holdAdvance,
    this.lockPaging = false,
    required this.handlers,
    required this.cleanView,
    required this.onCleanViewChanged,
  });

  final ReelFeedTab tab;
  final bool visible;

  /// One of the feed's sheets (comments, •••, report) is open over a reel
  /// that keeps playing: it loops there instead of moving on, so the reel
  /// under the sheet stays the one the sheet is about.
  final bool holdAdvance;

  /// A reel's description panel is open: swiping doesn't page.
  final bool lockPaging;
  final ReelHandlers handlers;
  final bool cleanView;
  final ValueChanged<bool> onCleanViewChanged;

  @override
  ConsumerState<_ReelFeed> createState() => _ReelFeedState();
}

class _ReelFeedState extends ConsumerState<_ReelFeed> {
  late final PageController _pages;

  @override
  void initState() {
    super.initState();
    // Made here, not on first use: an empty feed never builds the pager, and
    // dispose would then be the first use, when `ref` can no longer be read.
    _pages = PageController(
      initialPage: ref.read(reelFeedProvider(widget.tab)).currentIndex,
    );
    _ensureLoaded();
  }

  /// Loads the first page; also when the feed is made afresh while this
  /// stays on screen (signing in or out rebuilds it).
  void _ensureLoaded() {
    Future.microtask(() {
      if (mounted) {
        ref.read(reelFeedProvider(widget.tab).notifier).ensureLoaded();
      }
    });
  }

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  /// A refresh (sign-in, joining a space, pull to refresh) or a re-attached
  /// pager can leave the page shown and [ReelFeedState.currentIndex] apart;
  /// bring the pager back to the feed's reel once nothing is scrolling.
  void _keepPagerOnCurrent(int current) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_pages.hasClients) return;
      final position = _pages.position;
      if (position.isScrollingNotifier.value) return;
      if ((_pages.page ?? 0).round() != current) _pages.jumpToPage(current);
    });
  }

  void _next() {
    if (!_pages.hasClients) return;
    _pages.nextPage(
      duration: LearnMotion.of(context)(const Duration(milliseconds: 350)),
      curve: LearnMotion.inOut,
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(reelFeedProvider(widget.tab));
    final notifier = ref.read(reelFeedProvider(widget.tab).notifier);
    final events = ref.watch(reelEventsQueueProvider);
    final autoAdvance =
        ref.watch(reelAutoAdvanceProvider) && !widget.holdAdvance;
    final l10n = context.l10n;

    if (!state.hasLoaded && !state.isLoading) _ensureLoaded();
    if (!state.hasLoaded || (state.isLoading && state.reels.isEmpty)) {
      return const Center(
        child: CircularProgressIndicator(color: Colors.white),
      );
    }
    if (state.reels.isEmpty) {
      if (state.error != null) {
        return _Message(
          icon: AppAssets.monitorPlay,
          title: l10n.learn_feed_error,
          action: l10n.learn_retry,
          onAction: notifier.refresh,
        );
      }
      return widget.tab == ReelFeedTab.following
          ? _Message(
            icon: AppAssets.connectUnselected,
            title: l10n.learn_following_empty_title,
            body: l10n.learn_following_empty_body,
            action: l10n.learn_discover_spaces,
            onAction:
                () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const DiscoverGroupsScreen(),
                  ),
                ),
          )
          : _Message(
            icon: AppAssets.monitorPlay,
            title: l10n.learn_feed_empty_title,
            body: l10n.learn_feed_empty_body,
            action: l10n.learn_retry,
            onAction: notifier.refresh,
          );
    }

    final reels = state.reels;
    final pageCount = reels.length + (state.hasMore ? 1 : 0);
    // Not clamped to the reels: on the "loading more" page no reel plays.
    final current = state.currentIndex.clamp(0, pageCount - 1);
    _keepPagerOnCurrent(current);
    return RefreshIndicator(
      onRefresh: () async {
        await notifier.refresh();
        if (_pages.hasClients) _pages.jumpToPage(0);
      },
      child: PageView.builder(
        controller: _pages,
        scrollDirection: Axis.vertical,
        physics:
            widget.lockPaging ? const NeverScrollableScrollPhysics() : null,
        // Builds the next and previous reel, so they're ready when swiped
        // to; with the visible one, at most three players exist.
        allowImplicitScrolling: true,
        itemCount: pageCount,
        onPageChanged: notifier.setCurrentIndex,
        itemBuilder: (context, i) {
          if (i >= reels.length) {
            if (state.loadMoreFailed && !state.isLoadingMore) {
              return _Message(
                icon: AppAssets.monitorPlay,
                title: l10n.learn_feed_error,
                action: l10n.learn_retry,
                onAction: notifier.loadMore,
              );
            }
            return const Center(
              child: CircularProgressIndicator(color: Colors.white),
            );
          }
          final reel = reels[i];
          final active = i == current;
          return reel.isVideo
              ? ReelVideoPage(
                key: ValueKey(reel.id),
                reel: reel,
                active: active,
                visible: widget.visible,
                autoAdvance: autoAdvance,
                handlers: widget.handlers,
                events: events,
                onFinished: _next,
                cleanView: widget.cleanView,
                onCleanViewChanged: widget.onCleanViewChanged,
              )
              : ReelCarouselPage(
                key: ValueKey(reel.id),
                reel: reel,
                active: active,
                visible: widget.visible,
                autoAdvance: autoAdvance,
                handlers: widget.handlers,
                events: events,
                onFinished: _next,
                cleanView: widget.cleanView,
                onCleanViewChanged: widget.onCleanViewChanged,
              );
        },
      ),
    );
  }
}

/// Empty, guest and error states (Figma L5): a 56pt icon, a title, a line
/// of text and a plum pill button, centred on the dark feed.
class _Message extends StatelessWidget {
  const _Message({
    required this.icon,
    required this.title,
    this.body,
    required this.action,
    required this.onAction,
  });

  final IconData icon;
  final String title;
  final String? body;
  final String action;
  final VoidCallback onAction;

  @override
  Widget build(BuildContext context) {
    final base = Theme.of(context).textTheme.bodyMedium ?? const TextStyle();
    final body = this.body;
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 65),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 56, color: Colors.white),
            const SizedBox(height: 12),
            Text(
              title,
              textAlign: TextAlign.center,
              style: base.copyWith(
                fontSize: 20,
                height: 24 / 20,
                fontWeight: FontWeight.w600,
                color: Colors.white,
              ),
            ),
            if (body != null) ...[
              const SizedBox(height: 12),
              Text(
                body,
                textAlign: TextAlign.center,
                style: base.copyWith(
                  fontSize: 14,
                  height: 18 / 14,
                  color: LearnStyle.bodyDim,
                ),
              ),
            ],
            const SizedBox(height: 12),
            FilledButton(
              onPressed: onAction,
              style: FilledButton.styleFrom(
                backgroundColor: LearnStyle.primaryButton,
                foregroundColor: Colors.white,
                shape: const StadiumBorder(),
                padding: const EdgeInsets.symmetric(
                  horizontal: 24,
                  vertical: 12,
                ),
                minimumSize: const Size(0, 44),
                textStyle: base.copyWith(
                  fontSize: 16,
                  height: 20 / 16,
                  fontWeight: FontWeight.w600,
                ),
              ),
              child: Text(action),
            ),
          ],
        ),
      ),
    );
  }
}
