import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_pecha/core/config/router/app_routes.dart';
import 'package:flutter_pecha/core/constants/app_assets.dart';
import 'package:flutter_pecha/core/extensions/context_ext.dart';
import 'package:flutter_pecha/core/theme/app_colors.dart';
import 'package:flutter_pecha/core/utils/network_image_utils.dart';
import 'package:flutter_pecha/core/widgets/cached_network_image_widget.dart';
import 'package:flutter_pecha/core/widgets/live_indicators.dart';
import 'package:flutter_pecha/core/widgets/responsive_cover_image.dart';
import 'package:flutter_pecha/features/group_profile/domain/entities/group_event.dart';
import 'package:flutter_pecha/features/group_profile/presentation/utils/group_analytics.dart';
import 'package:flutter_pecha/features/group_profile/presentation/utils/group_event_live_utils.dart';
import 'package:flutter_pecha/features/home/presentation/home_screen_constants.dart';
import 'package:flutter_pecha/features/home/presentation/providers/home_live_events_provider.dart';
import 'package:flutter_pecha/features/home/presentation/utils/home_analytics.dart';
import 'package:flutter_pecha/features/home/presentation/utils/home_live_event_navigation.dart';
import 'package:flutter_pecha/features/home/presentation/widgets/verse_of_day_carousel.dart';
import 'package:flutter_pecha/shared/widgets/reusable_youtube_player.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:visibility_detector/visibility_detector.dart';
import 'package:youtube_player_flutter/youtube_player_flutter.dart';

/// "Live Events" at the top of Home: the sessions live now in the spaces the
/// user is a member of, one card each. Nothing shows when none is live.
/// The card in view plays its stream, muted until the user turns sound on;
/// a tap opens the event as the old today's-events pill did, straight into
/// the stream or the live text when the user attends it. Under each stream,
/// as under a YouTube video, sit the space's avatar and the event's title
/// ([HomeLiveEventInfo]); a tap there opens the space instead.
class HomeLiveEventsSection extends ConsumerStatefulWidget {
  const HomeLiveEventsSection({super.key});

  /// The stream's height; the line under it comes on top.
  static const cardHeight = 220.0;
  static const _sidePadding = 16.0;

  @override
  ConsumerState<HomeLiveEventsSection> createState() =>
      _HomeLiveEventsSectionState();
}

class _HomeLiveEventsSectionState extends ConsumerState<HomeLiveEventsSection> {
  final _controller = PageController();
  int _page = 0;

  /// Sound stays as the user left it from one card to the next.
  bool _muted = true;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _open(GroupEvent event, int position) {
    ref
        .read(homeAnalyticsProvider)
        .cardTapped(
          section: HomeSection.liveEvents,
          targetId: event.id,
          position: position,
        );
    openHomeLiveEvent(context, event.id);
  }

  void _openSpace(GroupEvent event) {
    context.push(
      AppRoutes.groupProfilePath(
        event.groupId,
        source: GroupViewSource.homeLiveEvents,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // Looked at again every minute: a session that ends goes at once.
    final events = ref.watch(homeLiveNowProvider);
    if (events.isEmpty) return const SizedBox.shrink();
    final page = _page.clamp(0, events.length - 1);

    return Padding(
      padding: const EdgeInsets.only(bottom: HomeScreenConstants.cardSpacing),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: Row(
              children: [
                const LiveDot(),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    context.l10n.home_live_events,
                    strutStyle: context.tibetanStrutStyle(18, compact: true),
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontSize: 18,
                      fontWeight: FontWeight.w600,
                      height: 22 / 18,
                    ),
                  ),
                ),
              ],
            ),
          ),
          // Every page is as tall as the tallest line under a stream, so
          // a one-line title leaves room below it rather than the page view
          // changing height mid-swipe.
          LayoutBuilder(
            builder:
                (context, constraints) => SizedBox(
                  height:
                      HomeLiveEventsSection.cardHeight +
                      HomeLiveEventInfo.heightFor(
                        context,
                        events,
                        width:
                            constraints.maxWidth -
                            2 * HomeLiveEventsSection._sidePadding,
                      ),
                  child: PageView.builder(
                    controller: _controller,
                    itemCount: events.length,
                    onPageChanged: (page) => setState(() => _page = page),
                    itemBuilder:
                        (context, index) => Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: HomeLiveEventsSection._sidePadding,
                          ),
                          child: HomeLiveEventCard(
                            // A card stays with its event: when a session
                            // ends and the others move up, none keeps
                            // another's player.
                            key: ValueKey(events[index].id),
                            event: events[index],
                            playing: index == page,
                            muted: _muted,
                            onMutedChanged:
                                (muted) => setState(() => _muted = muted),
                            onTap: () => _open(events[index], index),
                            onSpaceTap: () => _openSpace(events[index]),
                          ),
                        ),
                  ),
                ),
          ),
          if (events.length > 1) ...[
            const SizedBox(height: 10),
            VerseOfDayPageDots(count: events.length, current: page),
          ],
        ],
      ),
    );
  }
}

/// One live session: its stream playing when [playing] and the event has
/// one, under the event's picture (or the stream's) until the first frame
/// plays, and [HomeLiveEventInfo] below it. The stream is always
/// [HomeLiveEventsSection.cardHeight] tall, so every card crops it alike;
/// room the line leaves stays empty below it. The LIVE tag sits on top; a
/// tap on the stream, anywhere but the sound button, calls [onTap], and a
/// tap on the line below calls [onSpaceTap].
class HomeLiveEventCard extends StatefulWidget {
  const HomeLiveEventCard({
    super.key,
    required this.event,
    this.onTap,
    this.onSpaceTap,
    this.playing = false,
    this.muted = true,
    this.onMutedChanged,
  });

  final GroupEvent event;
  final VoidCallback? onTap;

  /// Opens the event's space, from the avatar and title under the stream.
  final VoidCallback? onSpaceTap;

  /// The card in view: it plays its stream while on screen.
  final bool playing;
  final bool muted;
  final ValueChanged<bool>? onMutedChanged;

  @override
  State<HomeLiveEventCard> createState() => _HomeLiveEventCardState();
}

class _HomeLiveEventCardState extends State<HomeLiveEventCard> {
  static const _radius = 12.0;
  static const _playSize = 52.0;

  /// Played at least once at this size: enough that the stream shows.
  static const _visibleToPlay = 0.5;

  YoutubePlayerController? _player;
  late final AppLifecycleListener _lifecycle;

  /// The stream has shown a frame: the picture over it can go.
  bool _started = false;
  bool _onScreen = false;
  bool _appShown = true;

  String? get _videoId => GroupEventLiveUtils.videoIdOf(widget.event);

  bool get _plays => widget.playing && _videoId != null;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onHide: () {
        _appShown = false;
        _sync();
      },
      onShow: () {
        _appShown = true;
        _sync();
      },
    );
  }

  @override
  void didUpdateWidget(HomeLiveEventCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_plays) {
      // Its player is gone with it; a later turn starts from the picture.
      _player = null;
      _started = false;
      _onScreen = false;
      return;
    }
    if (GroupEventLiveUtils.videoIdOf(oldWidget.event) != _videoId) {
      // A new stream gets a new player: the picture stays over it until it
      // plays, as for the first.
      _player = null;
      _started = false;
    }
    if (oldWidget.muted != widget.muted) {
      final player = _player;
      if (player != null) widget.muted ? player.mute() : player.unMute();
    }
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  /// Plays while the card is on screen and the app in front, pauses else:
  /// covered by another page, on another tab, scrolled away or in the
  /// background.
  void _sync() {
    final player = _player;
    if (player == null || !player.value.isReady) return;
    if (_onScreen && _appShown) {
      player.play();
    } else {
      player.pause();
    }
  }

  /// Stopped before the event page opens, which plays the same stream: the
  /// two must never be heard at once, whenever the card notices it is
  /// covered.
  void _open() {
    if (_player?.value.isReady ?? false) _player!.pause();
    widget.onTap?.call();
  }

  /// The space page does not play the stream, but the card is covered all
  /// the same.
  void _openSpace() {
    if (_player?.value.isReady ?? false) _player!.pause();
    widget.onSpaceTap?.call();
  }

  void _onVisibilityChanged(VisibilityInfo info) {
    // The detector can report once more after the card has gone.
    if (!mounted) return;
    final onScreen = info.visibleFraction >= _visibleToPlay;
    if (onScreen == _onScreen) return;
    _onScreen = onScreen;
    _sync();
  }

  void _onPlayingChanged(bool playing) {
    if (!mounted) return;
    if (playing && !_started) setState(() => _started = true);
    // Autoplay can start before the card is known to be on screen.
    if (playing && !(_onScreen && _appShown)) _player?.pause();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final videoId = _videoId;
    final plays = _plays;
    final stream = ClipRRect(
      borderRadius: BorderRadius.circular(_radius),
      child: ColoredBox(
        color: isDark ? AppColors.surfaceVariantDark : AppColors.grey100,
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (plays && videoId != null)
              VisibilityDetector(
                key: ValueKey('home-live-${widget.event.id}'),
                onVisibilityChanged: _onVisibilityChanged,
                child: _CoverCrop(
                  child: ReusableYoutubePlayer(
                    key: ValueKey(videoId),
                    videoUrl: 'https://www.youtube.com/watch?v=$videoId',
                    autoPlay: true,
                    mute: widget.muted,
                    onControllerCreated: (player) => _player = player,
                    onReady: _sync,
                    onStateChanged: _onPlayingChanged,
                  ),
                ),
              ),
            IgnorePointer(
              child: AnimatedOpacity(
                opacity: plays && _started ? 0 : 1,
                duration: const Duration(milliseconds: 300),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    _picture(isDark),
                    const ColoredBox(color: Color(0x33000000)),
                    Center(
                      child: Container(
                        width: _playSize,
                        height: _playSize,
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.92),
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(
                          Icons.play_arrow_rounded,
                          color: Color(0xFF1C1C1C),
                          size: 28,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            // Above the stream, so a tap opens the event rather than
            // reaching the player.
            Semantics(
              container: true,
              button: true,
              label: '${context.l10n.event_live_badge}, ${widget.event.title}',
              excludeSemantics: true,
              child: Material(
                type: MaterialType.transparency,
                child: InkWell(onTap: widget.onTap == null ? null : _open),
              ),
            ),
            const Positioned(
              left: 8,
              top: 8,
              // The card's label says LIVE already.
              child: IgnorePointer(child: ExcludeSemantics(child: LiveBadge())),
            ),
            if (plays && _started)
              Positioned(
                right: 8,
                bottom: 8,
                child: _SoundButton(
                  muted: widget.muted,
                  onPressed: () => widget.onMutedChanged?.call(!widget.muted),
                ),
              ),
          ],
        ),
      ),
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(height: HomeLiveEventsSection.cardHeight, child: stream),
        HomeLiveEventInfo(
          event: widget.event,
          onTap: widget.onSpaceTap == null ? null : _openSpace,
        ),
      ],
    );
  }

  /// The event's cover; the stream's YouTube thumbnail when it has none.
  Widget _picture(bool isDark) {
    final image = widget.event.image;
    if (image != null && !image.isEmpty) {
      return ResponsiveCoverImage(image: image, fit: BoxFit.cover);
    }
    final videoId = _videoId;
    if (videoId != null) {
      return CachedNetworkImageWidget(
        imageUrl: 'https://img.youtube.com/vi/$videoId/hqdefault.jpg',
        fit: BoxFit.cover,
      );
    }
    return Icon(
      AppAssets.calendarDots,
      size: 40,
      color: isDark ? AppColors.grey500 : AppColors.grey600,
    );
  }
}

/// The line under a live stream, as under a YouTube video: the space's
/// avatar and the event's title, at most two lines. A tap calls [onTap],
/// which opens the event's space.
class HomeLiveEventInfo extends StatelessWidget {
  const HomeLiveEventInfo({super.key, required this.event, this.onTap});

  final GroupEvent event;
  final VoidCallback? onTap;

  // A caption tucked under the stream, smaller than the section's own
  // "Live Events" heading (18), so it reads as part of the card.
  static const _top = 8.0;
  static const _avatarSize = 28.0;
  static const _avatarGap = 10.0;
  static const _maxLines = 2;
  static const _titleSize = 14.0;

  /// How tall the tallest of [events]' lines is at [width], the card's
  /// width, with the user's text size.
  static double heightFor(
    BuildContext context,
    Iterable<GroupEvent> events, {
    required double width,
  }) {
    final textWidth = math.max(0.0, width - _avatarSize - _avatarGap);
    final style = _titleStyle(context);
    final strut = context.tibetanStrutStyle(_titleSize, compact: true);
    var tallest = _avatarSize;
    for (final event in events) {
      final painter = TextPainter(
        text: TextSpan(text: event.title, style: style),
        strutStyle: strut,
        maxLines: _maxLines,
        ellipsis: '…',
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
        locale: Localizations.maybeLocaleOf(context),
      )..layout(maxWidth: textWidth);
      tallest = math.max(tallest, painter.height);
      painter.dispose();
    }
    return _top + tallest;
  }

  static TextStyle _titleStyle(BuildContext context) =>
      DefaultTextStyle.of(context).style.merge(
        Theme.of(context).textTheme.titleMedium?.copyWith(
          fontSize: _titleSize,
          fontWeight: FontWeight.w600,
          height: 20 / _titleSize,
        ),
      );

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final avatarUrl = event.groupAvatarUrl;
    final hasAvatar = avatarUrl != null && avatarUrl.isNotEmpty;
    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.only(top: _top),
          child: Row(
            children: [
              CircleAvatar(
                radius: _avatarSize / 2,
                backgroundColor:
                    isDark ? AppColors.surfaceVariantDark : AppColors.grey100,
                backgroundImage:
                    hasAvatar ? avatarUrl.cachedNetworkImageProvider : null,
                onBackgroundImageError: hasAvatar ? reportImageLoadError : null,
                child:
                    hasAvatar
                        ? null
                        : Icon(
                          AppAssets.usersThree,
                          size: 14,
                          color: isDark ? AppColors.grey500 : AppColors.grey600,
                        ),
              ),
              const SizedBox(width: _avatarGap),
              Expanded(
                child: Text(
                  event.title,
                  maxLines: _maxLines,
                  overflow: TextOverflow.ellipsis,
                  strutStyle: context.tibetanStrutStyle(
                    _titleSize,
                    compact: true,
                  ),
                  style: _titleStyle(context),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Fills the card with a 16:9 [child], cut at the sides or the top and
/// bottom as a cover picture is.
class _CoverCrop extends StatelessWidget {
  const _CoverCrop({required this.child});

  static const _ratio = 16 / 9;

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = math.max(
          constraints.maxWidth,
          constraints.maxHeight * _ratio,
        );
        final height = width / _ratio;
        return ClipRect(
          child: OverflowBox(
            minWidth: width,
            maxWidth: width,
            minHeight: height,
            maxHeight: height,
            child: child,
          ),
        );
      },
    );
  }
}

/// Turns the stream's sound on or off.
class _SoundButton extends StatelessWidget {
  const _SoundButton({required this.muted, required this.onPressed});

  final bool muted;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip:
          muted
              ? context.l10n.group_chat_media_unmute
              : context.l10n.group_chat_media_mute,
      onPressed: onPressed,
      iconSize: 20,
      style: IconButton.styleFrom(
        backgroundColor: Colors.black.withValues(alpha: 0.5),
        foregroundColor: Colors.white,
        minimumSize: const Size(36, 36),
        padding: EdgeInsets.zero,
      ),
      icon: Icon(muted ? Icons.volume_off_rounded : Icons.volume_up_rounded),
    );
  }
}
