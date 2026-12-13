import 'package:flutter/material.dart';
import 'package:flutter_pecha/core/extensions/context_ext.dart';
import 'package:flutter_pecha/features/reader/constants/reader_constants.dart';
import 'package:flutter_pecha/features/reader/presentation/style/reader_palette.dart';
import 'package:flutter_pecha/features/recitation/presentation/providers/recitation_live_notifier.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// "Follow live" at the bottom of the page, while the person reads on their
/// own during a live recitation: it takes the page back to the live verse and
/// follows again, as tapping the Paused pill at the top does. Away while the
/// page follows the room, or while the room has no position.
class RecitationFollowLiveButton extends ConsumerWidget {
  final String eventId;

  const RecitationFollowLiveButton({super.key, required this.eventId});

  static const _radius = BorderRadius.all(Radius.circular(24));

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final shown = ref.watch(
      recitationLiveProvider(
        eventId,
      ).select((s) => s.hasPosition && !s.isFollowing),
    );
    final palette = ReaderPalette.resolve(Theme.of(context), ref);

    return AnimatedSwitcher(
      duration: ReaderConstants.focusModeDuration,
      switchInCurve: Curves.easeOut,
      switchOutCurve: Curves.easeIn,
      transitionBuilder:
          (child, animation) => FadeTransition(
            opacity: animation,
            child: ScaleTransition(
              scale: Tween(begin: 0.9, end: 1.0).animate(animation),
              child: child,
            ),
          ),
      child:
          shown
              ? Material(
                key: const ValueKey('follow-live'),
                // The page's ink and paper swapped, so it reads on a light
                // page and a dark one alike.
                color: palette.ink,
                borderRadius: _radius,
                elevation: 3,
                shadowColor: Colors.black.withValues(alpha: 0.3),
                child: InkWell(
                  borderRadius: _radius,
                  onTap:
                      () =>
                          ref
                              .read(recitationLiveProvider(eventId).notifier)
                              .resumeFollowing(),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 22,
                      vertical: 12,
                    ),
                    child: Text(
                      context.l10n.reader_follow_live,
                      style: TextStyle(
                        color: palette.background,
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              )
              : const SizedBox.shrink(key: ValueKey('following')),
    );
  }
}
