import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_pecha/core/brand/brand.dart';
import 'package:flutter_pecha/features/home/presentation/home_screen_constants.dart';
import 'package:flutter_pecha/features/home/presentation/providers/home_live_events_provider.dart';
import 'package:flutter_pecha/features/home/presentation/widgets/home_live_events_section.dart';
import 'package:flutter_pecha/features/home/presentation/widgets/verse_of_day_skeleton.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The top of Home, above the feed, in an order that follows
/// [homeLiveNowProvider]. With a session live, the live carousel leads and
/// the verse of the day sits below My practices:
///
/// Live Events → shortcuts → My practices → Verse of the day → Events
///
/// With none, the verse leads, as before live sessions came to Home:
///
/// Verse of the day → shortcuts → My practices → Events
///
/// Until Home knows whether a session is live ([homeLiveSettledProvider], or
/// [homeLiveSettleTimeout] at most), a placeholder the verse's size leads, so
/// the verse never shows on top and then moves down.
///
/// The verse keeps its state (the page the user swiped to) when it moves.
///
/// A null section is left out with the gap below it: the brand has that
/// feature off. Live Events go with spaces.
class HomeLeadSections extends ConsumerStatefulWidget {
  const HomeLeadSections({
    super.key,
    required this.verseOfDay,
    required this.shortcuts,
    required this.myPractices,
    required this.myEvents,
  });

  final Widget verseOfDay;
  final Widget? shortcuts;
  final Widget? myPractices;
  final Widget? myEvents;

  @override
  ConsumerState<HomeLeadSections> createState() => _HomeLeadSectionsState();
}

class _HomeLeadSectionsState extends ConsumerState<HomeLeadSections> {
  /// Moves the verse with its state, rather than building it afresh, when a
  /// session starts or ends.
  final _verseOfDayKey = GlobalKey();

  /// Home knows whether a session is live, or has stopped waiting to know.
  /// Once true it stays true: a later read keeps the order it gave.
  bool _settled = false;
  Timer? _settleTimeout;

  @override
  void initState() {
    super.initState();
    _settleTimeout = Timer(homeLiveSettleTimeout, () {
      if (mounted) setState(() => _settled = true);
    });
  }

  @override
  void dispose() {
    _settleTimeout?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Without spaces there is no live session to wait for.
    if (!_settled &&
        (!Brand.featureSpaces || ref.watch(homeLiveSettledProvider))) {
      _settled = true;
      _settleTimeout?.cancel();
    }
    const gap = SizedBox(height: HomeScreenConstants.cardSpacing);
    final shortcuts = widget.shortcuts;
    final myPractices = widget.myPractices;
    final myEvents = widget.myEvents;
    if (!_settled) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const VerseOfDaySkeleton(),
          gap,
          if (shortcuts != null) ...[shortcuts, gap],
          if (myPractices != null) ...[myPractices, gap],
          if (myEvents != null) myEvents,
        ],
      );
    }

    final liveNow =
        Brand.featureSpaces &&
        ref.watch(homeLiveNowProvider.select((events) => events.isNotEmpty));
    final verseOfDay = KeyedSubtree(
      key: _verseOfDayKey,
      child: widget.verseOfDay,
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (liveNow) ...[
          const SizedBox(height: 8),
          // With its own spacing below.
          const HomeLiveEventsSection(),
        ] else ...[
          verseOfDay,
          gap,
        ],
        if (shortcuts != null) ...[shortcuts, gap],
        if (myPractices != null) ...[myPractices, gap],
        if (liveNow) ...[verseOfDay, gap],
        if (myEvents != null) myEvents,
      ],
    );
  }
}
