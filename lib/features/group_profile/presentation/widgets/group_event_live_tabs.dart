import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_pecha/core/constants/app_assets.dart';
import 'package:flutter_pecha/core/extensions/context_ext.dart';
import 'package:flutter_pecha/core/storage/preferences_service.dart';
import 'package:flutter_pecha/core/storage/storage_keys.dart';
import 'package:flutter_pecha/core/theme/app_colors.dart';
import 'package:flutter_pecha/features/auth/presentation/providers/state_providers.dart';
import 'package:flutter_pecha/features/auth/presentation/widgets/login_drawer.dart';
import 'package:flutter_pecha/features/group_chat/domain/prayer_requests_filter.dart';
import 'package:flutter_pecha/features/group_chat/domain/prayer_room_scope.dart';
import 'package:flutter_pecha/features/group_chat/presentation/providers/group_chat_providers.dart';
import 'package:flutter_pecha/features/group_chat/data/models/chat_message_dto.dart';
import 'package:flutter_pecha/features/group_chat/presentation/providers/prayer_requests_providers.dart';
import 'package:flutter_pecha/features/group_chat/presentation/widgets/prayer_requests_sheet.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Whether live event pages open on their prayer requests panel (#1378).
/// Open until someone closes it; the choice carries to the next event.
class EventPrayerPanelOpenNotifier extends StateNotifier<bool> {
  EventPrayerPanelOpenNotifier()
    : super(
        SharedPreferencesService.instance.getSync<bool>(
              StorageKeys.eventPrayerPanelOpen,
            ) ??
            true,
      ) {
    unawaited(_load());
  }

  /// Set once the reader opens or closes the panel, so a late read of the
  /// stored value cannot undo it.
  bool _changed = false;

  Future<void> _load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!mounted || _changed) return;
      state = prefs.getBool(StorageKeys.eventPrayerPanelOpen) ?? true;
    } catch (_) {
      // No preferences (tests, a failed plugin): the panel opens.
    }
  }

  Future<void> setOpen(bool open) async {
    _changed = true;
    if (state == open) return;
    state = open;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(StorageKeys.eventPrayerPanelOpen, open);
    } catch (_) {
      // Remembered for this run only.
    }
  }
}

final eventPrayerPanelOpenProvider =
    StateNotifierProvider<EventPrayerPanelOpenNotifier, bool>(
      (ref) => EventPrayerPanelOpenNotifier(),
    );

/// What sits under a live event's stream (#1378, design I): the event's
/// prayer requests in a panel that fills the space, open by default.
/// Closing it (a swipe down on its top, or [belowLabel]) shows [below], the
/// plan's days or the text, under a one-row card that opens it again.
/// [below] stays mounted meanwhile, so the reader keeps its place; the
/// requests list comes back where it was left too.
class GroupEventPrayerPanel extends ConsumerStatefulWidget {
  const GroupEventPrayerPanel({
    super.key,
    required this.eventId,
    required this.count,
    required this.belowLabel,
    required this.belowHint,
    required this.below,
    this.source,
  });

  final String eventId;

  /// The event's request count when the page loaded, shown beside the
  /// title when above zero until the requests publish a newer one.
  final int count;

  /// Names [below] on the button that closes the panel: Plans, Text.
  final String belowLabel;

  /// Says how to reach [below]: "Swipe down for the plan days".
  final String belowHint;

  final Widget below;

  /// What showed the requests, for `prayer_requests_opened`.
  final String? source;

  static const Key closedCardKey = ValueKey('event-prayer-panel-closed');
  static const Key headerKey = ValueKey('event-prayer-panel-header');

  @override
  ConsumerState<GroupEventPrayerPanel> createState() =>
      _GroupEventPrayerPanelState();
}

class _GroupEventPrayerPanelState extends ConsumerState<GroupEventPrayerPanel> {
  /// How far down the requests list was when the panel last closed.
  double _listOffset = 0;

  @override
  void didUpdateWidget(GroupEventPrayerPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.eventId != widget.eventId) _listOffset = 0;
  }

  @override
  Widget build(BuildContext context) {
    final eventId = widget.eventId;
    final open = ref.watch(eventPrayerPanelOpenProvider);
    final notifier = ref.read(eventPrayerPanelOpenProvider.notifier);
    // Adding or deleting a request moves the room's live count; the
    // event's own is only where it starts.
    final count =
        ref.watch(prayerRequestCountProvider(PrayerRoomScope.event(eventId))) ??
        widget.count;
    return Stack(
      fit: StackFit.expand,
      children: [
        // Kept alive under the panel; hidden, it takes no taps or frames.
        Visibility(
          visible: !open,
          maintainState: true,
          child: Column(
            children: [
              _ClosedCard(
                key: GroupEventPrayerPanel.closedCardKey,
                eventId: eventId,
                count: count,
                showsNewest: !open,
                onOpen: () => unawaited(notifier.setOpen(true)),
              ),
              Expanded(child: widget.below),
            ],
          ),
        ),
        if (open)
          _OpenPanel(
            eventId: eventId,
            count: count,
            belowLabel: widget.belowLabel,
            belowHint: widget.belowHint,
            source: widget.source,
            initialListOffset: _listOffset,
            onListScrolled: (offset) => _listOffset = offset,
            onClose: () => unawaited(notifier.setOpen(false)),
          ),
      ],
    );
  }
}

class _OpenPanel extends StatefulWidget {
  const _OpenPanel({
    required this.eventId,
    required this.count,
    required this.belowLabel,
    required this.belowHint,
    required this.onClose,
    required this.initialListOffset,
    required this.onListScrolled,
    this.source,
  });

  final String eventId;
  final int count;
  final String belowLabel;
  final String belowHint;
  final VoidCallback onClose;
  final String? source;

  /// Where the requests list starts, and where it is as it scrolls.
  final double initialListOffset;
  final ValueChanged<double> onListScrolled;

  @override
  State<_OpenPanel> createState() => _OpenPanelState();
}

class _OpenPanelState extends State<_OpenPanel> {
  /// Pixels dragged down on the header in the current gesture.
  double _pulled = 0;

  static const double _closePull = 48;
  static const double _closeVelocity = 300;

  void _onDragUpdate(DragUpdateDetails details) {
    _pulled += details.primaryDelta ?? 0;
  }

  void _onDragEnd(DragEndDetails details) {
    final velocity = details.primaryVelocity ?? 0;
    final pulled = _pulled;
    _pulled = 0;
    if (velocity > _closeVelocity || (velocity >= 0 && pulled >= _closePull)) {
      widget.onClose();
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = isDark ? AppColors.textTertiaryDark : AppColors.textSecondary;
    final primary = isDark ? AppColors.textPrimaryDark : AppColors.textPrimary;
    return Material(
      color: Theme.of(context).scaffoldBackgroundColor,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Only the header closes the panel: a drag in the list scrolls it.
          GestureDetector(
            key: GroupEventPrayerPanel.headerKey,
            behavior: HitTestBehavior.opaque,
            onVerticalDragStart: (_) => _pulled = 0,
            onVerticalDragUpdate: _onDragUpdate,
            onVerticalDragEnd: _onDragEnd,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  height: 18,
                  child: Center(
                    child: Container(
                      width: 40,
                      height: 5,
                      decoration: BoxDecoration(
                        color: isDark ? AppColors.grey800 : AppColors.grey300,
                        borderRadius: BorderRadius.circular(3),
                      ),
                    ),
                  ),
                ),
                SizedBox(
                  height: 40,
                  child: Row(
                    children: [
                      const SizedBox(width: 16),
                      // The title takes the row; the button sits at its end.
                      Expanded(
                        child: _Title(
                          count: widget.count,
                          color: primary,
                          countColor: muted,
                          fontSize: 17,
                        ),
                      ),
                      const SizedBox(width: 8),
                      TextButton(
                        onPressed: widget.onClose,
                        style: TextButton.styleFrom(
                          foregroundColor: primary,
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          minimumSize: const Size(44, 40),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              widget.belowLabel,
                              strutStyle: context.tibetanStrutStyle(14),
                              style: const TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(width: 4),
                            const Icon(AppAssets.caretDown, size: 16),
                          ],
                        ),
                      ),
                      const SizedBox(width: 4),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 2),
                  child: Text(
                    widget.belowHint,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    strutStyle: context.tibetanStrutStyle(12),
                    style: TextStyle(fontSize: 12, color: muted),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: NotificationListener<ScrollUpdateNotification>(
              onNotification: (notification) {
                // The list itself, not a row's own scrolling.
                if (notification.depth == 0 &&
                    notification.metrics.axis == Axis.vertical) {
                  widget.onListScrolled(notification.metrics.pixels);
                }
                return false;
              },
              child: GroupEventPrayerRequestsTab(
                eventId: widget.eventId,
                source: widget.source,
                initialScrollOffset: widget.initialListOffset,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// "Blessing request 128", the count muted.
class _Title extends StatelessWidget {
  const _Title({
    required this.count,
    required this.color,
    required this.countColor,
    required this.fontSize,
  });

  final int count;
  final Color color;
  final Color countColor;
  final double fontSize;

  @override
  Widget build(BuildContext context) {
    return Text.rich(
      TextSpan(
        text: context.l10n.event_prayer_requests,
        style: TextStyle(
          fontSize: fontSize,
          fontWeight: FontWeight.w700,
          color: color,
        ),
        children: [
          if (count > 0)
            TextSpan(
              text: '  $count',
              style: TextStyle(
                fontSize: fontSize - 3,
                fontWeight: FontWeight.w400,
                color: countColor,
              ),
            ),
        ],
      ),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      strutStyle: context.tibetanStrutStyle(fontSize),
    );
  }
}

/// The closed panel: the title, the count and the newest request on one
/// card. Tapping it opens the panel again. Showing it is not opening the
/// requests: nothing is logged and the room is not marked read.
class _ClosedCard extends ConsumerWidget {
  const _ClosedCard({
    super.key,
    required this.eventId,
    required this.count,
    required this.showsNewest,
    required this.onOpen,
  });

  final String eventId;
  final int count;

  /// False while the panel is open over the card, so it loads nothing.
  final bool showsNewest;
  final VoidCallback onOpen;

  /// The event's newest request. The list is in that order only under its
  /// first filter: sorted or narrowed some other way, the room's stored
  /// newest page joins it, and the latest of the two wins, so a request
  /// just added still shows.
  ChatMessageDTO? _newest(WidgetRef ref) {
    final scope = PrayerRoomScope.event(eventId);
    final list = ref.watch(prayerRequestsProvider(scope));
    final listed = list.requests.where(
      (request) => request.body.trim().isNotEmpty,
    );
    if (list.filter == PrayerRequestsFilter.initial) return listed.firstOrNull;
    final stored =
        ref
            .read(groupChatFirstPagesProvider)
            .prayerRoom(
              scope,
              filter: PrayerRequestsFilter.initial,
              translationLanguage: ref.read(prayerTranslationLanguageProvider),
              limit: 1,
            )
            .read()
            ?.page
            .messages
            .where((request) => request.body.trim().isNotEmpty)
            .firstOrNull;
    ChatMessageDTO? newest = stored;
    for (final request in listed) {
      if (newest == null || _postedAt(request).isAfter(_postedAt(newest))) {
        newest = request;
      }
    }
    return newest;
  }

  static DateTime _postedAt(ChatMessageDTO request) =>
      DateTime.tryParse(request.createdAt) ??
      DateTime.fromMillisecondsSinceEpoch(0);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = isDark ? AppColors.textTertiaryDark : AppColors.textSecondary;
    final primary = isDark ? AppColors.textPrimaryDark : AppColors.textPrimary;
    final canLoad = ref.watch(
      authProvider.select((auth) => auth.isLoggedIn && !auth.isGuest),
    );
    final newest = showsNewest && canLoad ? _newest(ref) : null;
    final name = newest?.senderName?.trim();
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
      child: Material(
        color: isDark ? AppColors.cardDark : AppColors.surfaceWhite,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: Theme.of(context).dividerColor),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onOpen,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: _Title(
                        count: count,
                        color: primary,
                        countColor: muted,
                        fontSize: 15,
                      ),
                    ),
                    Icon(AppAssets.caretUp, size: 16, color: primary),
                  ],
                ),
                if (newest != null) ...[
                  const SizedBox(height: 6),
                  Text.rich(
                    TextSpan(
                      children: [
                        if (name != null && name.isNotEmpty)
                          TextSpan(
                            text: '$name  ',
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                        TextSpan(text: newest.body.trim()),
                      ],
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    strutStyle: context.tibetanStrutStyle(14),
                    style: TextStyle(fontSize: 14, color: primary),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The event's prayer requests in the page itself. Without an account they
/// cannot load, so an invitation to sign in stands in their place.
class GroupEventPrayerRequestsTab extends ConsumerWidget {
  const GroupEventPrayerRequestsTab({
    super.key,
    required this.eventId,
    this.source,
    this.initialScrollOffset = 0,
  });

  final String eventId;

  /// What showed the requests, for `prayer_requests_opened`.
  final String? source;

  /// Where the list starts; see [PrayerRequestsSheet.initialScrollOffset].
  final double initialScrollOffset;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final canOpen = ref.watch(
      authProvider.select((auth) => auth.isLoggedIn && !auth.isGuest),
    );
    if (!canOpen) return const _SignInPrompt();
    return PrayerRequestsSheet.embedded(
      key: ValueKey(eventId),
      scope: PrayerRoomScope.event(eventId),
      source: source,
      initialScrollOffset: initialScrollOffset,
    );
  }
}

class _SignInPrompt extends ConsumerWidget {
  const _SignInPrompt();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              context.l10n.event_prayer_sign_in_hint,
              textAlign: TextAlign.center,
              strutStyle: context.tibetanStrutStyle(14),
              style: TextStyle(
                fontSize: 14,
                color:
                    isDark
                        ? AppColors.textTertiaryDark
                        : AppColors.textSecondary,
              ),
            ),
            const SizedBox(height: 12),
            TextButton(
              onPressed:
                  () => LoginDrawer.show(
                    context,
                    ref,
                    feature: 'prayer_requests',
                  ),
              child: Text(context.l10n.sign_in),
            ),
          ],
        ),
      ),
    );
  }
}
