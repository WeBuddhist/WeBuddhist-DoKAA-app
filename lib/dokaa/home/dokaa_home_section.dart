import 'package:flutter/material.dart';
import 'package:flutter_pecha/core/extensions/context_ext.dart';
import 'package:flutter_pecha/dokaa/calendar/dokaa_calendar_colors.dart';
import 'package:flutter_pecha/dokaa/calendar/dokaa_calendar_providers.dart';
import 'package:flutter_pecha/dokaa/calendar/dokaa_day_card.dart';
import 'package:flutter_pecha/dokaa/calendar/dokaa_festival_widgets.dart';
import 'package:flutter_pecha/features/calendar/presentation/providers/tibetan_calendar_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The calendar on Home: today's lunar date and the next festival. Needs no
/// sign-in and no connection.
class DokaaHomeSection extends ConsumerStatefulWidget {
  const DokaaHomeSection({super.key, required this.onOpenCalendar});

  final VoidCallback onOpenCalendar;

  @override
  ConsumerState<DokaaHomeSection> createState() => _DokaaHomeSectionState();
}

class _DokaaHomeSectionState extends ConsumerState<DokaaHomeSection>
    with WidgetsBindingObserver {
  DateTime _today = dateOnly(DateTime.now());

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// Back in the app on a later day: show the new today.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final today = dateOnly(DateTime.now());
    if (state != AppLifecycleState.resumed || today == _today) return;
    setState(() => _today = today);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final next = ref.watch(dokaaUpcomingFestivalsProvider(_today)).firstOrNull;
    final isSample =
        ref.watch(dokaaFestivalListProvider).valueOrNull?.isSample ?? false;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          DokaaDayCard(date: _today, onTap: widget.onOpenCalendar),
          if (next != null) ...[
            const SizedBox(height: 16),
            // "See all" goes to its own line when both don't fit.
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  l10n.dokaa_upcoming_festivals,
                  strutStyle: context.tibetanStrutStyle(18),
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                TextButton(
                  onPressed: widget.onOpenCalendar,
                  child: Text(
                    l10n.see_all,
                    strutStyle: context.tibetanStrutStyle(14),
                    style: TextStyle(
                      color: DokaaCalendarColors.of(context).accent,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
            if (isSample) ...[
              const DokaaSampleNotice(),
              const SizedBox(height: 10),
            ],
            DokaaFestivalCard(date: next, today: _today),
          ],
        ],
      ),
    );
  }
}
