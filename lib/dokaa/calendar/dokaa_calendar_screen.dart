import 'package:flutter/material.dart';
import 'package:flutter_pecha/core/constants/app_assets.dart';
import 'package:flutter_pecha/core/extensions/context_ext.dart';
import 'package:flutter_pecha/dokaa/calendar/dokaa_calendar_colors.dart';
import 'package:flutter_pecha/dokaa/calendar/dokaa_calendar_grid.dart';
import 'package:flutter_pecha/dokaa/calendar/dokaa_calendar_providers.dart';
import 'package:flutter_pecha/dokaa/calendar/dokaa_festival_widgets.dart';
import 'package:flutter_pecha/features/calendar/domain/models/moon_phase.dart';
import 'package:flutter_pecha/features/calendar/presentation/calendar_l10n_utils.dart';
import 'package:flutter_pecha/features/calendar/presentation/providers/tibetan_calendar_providers.dart';
import 'package:flutter_pecha/features/calendar/presentation/widgets/moon_phase_icon.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

/// DoKAA Calendar tab: the selected day's lunar date, the month with its
/// festivals and auspicious days, and the festivals coming up. Needs no
/// sign-in and no connection.
class DokaaCalendarScreen extends ConsumerStatefulWidget {
  const DokaaCalendarScreen({super.key, this.asTab = false});

  /// Shown as a bottom-nav tab: no back button.
  final bool asTab;

  @override
  ConsumerState<DokaaCalendarScreen> createState() =>
      _DokaaCalendarScreenState();
}

class _DokaaCalendarScreenState extends ConsumerState<DokaaCalendarScreen>
    with WidgetsBindingObserver {
  DateTime _today = dateOnly(DateTime.now());

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) showCalendarToday(ref);
    });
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
    showCalendarToday(ref);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = context.l10n;
    final colors = DokaaCalendarColors.of(context);
    final selected = ref.watch(selectedCalendarDayProvider);
    final month = ref.watch(
      dokaaMonthProvider(DateTime(selected.year, selected.month)),
    );
    final selectedFestivals = [
      for (final festival in month.festivals)
        if (festival.includes(selected)) festival,
    ];
    final upcoming = ref.watch(dokaaUpcomingFestivalsProvider(_today));
    final isSample =
        ref.watch(dokaaFestivalListProvider).valueOrNull?.isSample ?? false;

    return Scaffold(
      backgroundColor: colors.page,
      appBar: AppBar(
        automaticallyImplyLeading: !widget.asTab,
        scrolledUnderElevation: 0,
        backgroundColor: colors.page,
        title: Text(
          l10n.calendar_title,
          strutStyle: context.tibetanStrutStyle(22, compact: true),
          style: theme.textTheme.titleLarge?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => showCalendarToday(ref),
            child: Text(
              l10n.calendar_today,
              style: TextStyle(
                color: colors.accent,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: SafeArea(
        top: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
          children: [
            _DayHero(date: selected),
            for (final festival in selectedFestivals) ...[
              const SizedBox(height: 12),
              DokaaFestivalCard(date: festival, today: _today),
            ],
            const SizedBox(height: 16),
            DokaaCalendarGrid(today: _today),
            if (upcoming.isNotEmpty) ...[
              const SizedBox(height: 24),
              Text(
                l10n.dokaa_upcoming_festivals,
                strutStyle: context.tibetanStrutStyle(18),
                style: theme.textTheme.titleMedium?.copyWith(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                ),
              ),
              if (isSample) ...[
                const SizedBox(height: 8),
                const _SampleNotice(),
              ],
              for (final festival in upcoming) ...[
                const SizedBox(height: 10),
                DokaaFestivalCard(date: festival, today: _today),
              ],
            ],
          ],
        ),
      ),
    );
  }
}

/// The selected day: its Gregorian date, large lunar day, lunar month and
/// year, the moon, and the auspicious day when it is one.
class _DayHero extends ConsumerWidget {
  const _DayHero({required this.date});

  final DateTime date;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final l10n = context.l10n;
    final day = ref.watch(dokaaLunarDayProvider(date));
    final auspicious =
        ref
            .watch(dokaaMonthProvider(DateTime(date.year, date.month)))
            .auspicious[date];

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [DokaaCalendarColors.maroon, DokaaCalendarColors.maroonDeep],
        ),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  DateFormat.yMMMMEEEEd(dateFormatLocale(context)).format(date),
                  strutStyle: context.tibetanStrutStyle(14),
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: DokaaCalendarColors.cream,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  lunarDayLabel(l10n, day.lunarDay),
                  strutStyle: context.tibetanStrutStyle(32),
                  style: theme.textTheme.headlineMedium?.copyWith(
                    fontSize: 32,
                    fontWeight: FontWeight.w700,
                    color: Colors.white,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  [
                    lunarMonthLabel(context, l10n, day.lunarMonth),
                    if (day.tibetanYear case final year?) '$year',
                  ].join(' · '),
                  strutStyle: context.tibetanStrutStyle(14),
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: DokaaCalendarColors.cream,
                  ),
                ),
                if (auspicious != null) ...[
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: DokaaCalendarColors.marigold,
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(
                      observanceLabel(l10n, auspicious),
                      strutStyle: context.tibetanStrutStyle(13),
                      style: theme.textTheme.bodySmall?.copyWith(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: DokaaCalendarColors.maroonDeep,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 12),
          MoonPhaseIcon(phase: moonPhaseForLunarDay(day.lunarDay), size: 72),
        ],
      ),
    );
  }
}

/// Says the festival list hasn't been approved yet.
class _SampleNotice extends StatelessWidget {
  const _SampleNotice();

  @override
  Widget build(BuildContext context) {
    final colors = DokaaCalendarColors.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: colors.noticeFill,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Icon(AppAssets.calendarDots, size: 18, color: colors.auspiciousText),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              context.l10n.dokaa_sample_notice,
              strutStyle: context.tibetanStrutStyle(13),
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                fontSize: 13,
                color: colors.auspiciousText,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
