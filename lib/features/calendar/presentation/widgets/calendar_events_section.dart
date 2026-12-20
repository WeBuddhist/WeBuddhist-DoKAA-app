import 'package:flutter/material.dart';
import 'package:flutter_pecha/core/brand/brand.dart';
import 'package:flutter_pecha/core/core.dart';
import 'package:flutter_pecha/core/extensions/context_ext.dart';
import 'package:flutter_pecha/features/calendar/domain/models/calendar_event.dart';
import 'package:flutter_pecha/features/calendar/presentation/calendar_colors.dart';
import 'package:flutter_pecha/features/calendar/presentation/providers/tibetan_calendar_providers.dart';
import 'package:flutter_pecha/features/calendar/presentation/widgets/calendar_event_card.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The selected day's items: the first one, then "Show N more" for the rest.
/// Empty when the day has none.
class CalendarEventsSection extends ConsumerStatefulWidget {
  const CalendarEventsSection({super.key});

  @override
  ConsumerState<CalendarEventsSection> createState() =>
      _CalendarEventsSectionState();
}

class _CalendarEventsSectionState extends ConsumerState<CalendarEventsSection> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    // Another day starts collapsed.
    ref.listen(selectedCalendarDayProvider, (previous, next) {
      if (previous != next && _expanded) setState(() => _expanded = false);
    });
    final day = ref.watch(selectedCalendarDayProvider);
    // A space event's card opens its event page, which goes with spaces.
    final events = [
      for (final event in ref.watch(dayEventsProvider(day)))
        if (Brand.featureSpaces || event.kind != CalendarEventKind.group)
          event,
    ];
    if (events.isEmpty) return const SizedBox.shrink();

    final hidden = events.length - 1;
    final visible = _expanded ? events : events.take(1).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AnimatedSize(
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeInOut,
          alignment: Alignment.topCenter,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final event in visible) ...[
                CalendarEventCard(
                  key: ValueKey((
                    event.kind,
                    event.eventId,
                    event.date,
                    event.calendarType,
                    event.sourceName,
                    event.observance,
                    event.title,
                  )),
                  event: event,
                ),
                const SizedBox(height: 12),
              ],
            ],
          ),
        ),
        if (hidden > 0)
          _ShowMoreButton(
            expanded: _expanded,
            hidden: hidden,
            onTap: () => setState(() => _expanded = !_expanded),
          ),
      ],
    );
  }
}

/// Full-width pill: "Show 3 more ⌄" or "Show less ⌃".
class _ShowMoreButton extends StatelessWidget {
  const _ShowMoreButton({
    required this.expanded,
    required this.hidden,
    required this.onTap,
  });

  final bool expanded;
  final int hidden;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = context.l10n;
    final radius = BorderRadius.circular(14);

    return Material(
      color: CalendarColors.of(context).card(context),
      borderRadius: radius,
      child: InkWell(
        borderRadius: radius,
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 6),
          decoration: BoxDecoration(
            border: Border.all(color: theme.colorScheme.outline),
            borderRadius: radius,
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                expanded
                    ? l10n.show_less
                    : l10n.calendar_show_more_count(hidden),
                strutStyle: context.tibetanStrutStyle(14),
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w500,
                ),
              ),
              const SizedBox(width: 6),
              Icon(
                expanded ? AppAssets.caretUp : AppAssets.caretDown,
                size: 16,
                color: theme.colorScheme.onSurface,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
