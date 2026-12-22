import 'package:flutter/material.dart';
import 'package:flutter_pecha/core/constants/app_assets.dart';
import 'package:flutter_pecha/core/extensions/context_ext.dart';
import 'package:flutter_pecha/core/l10n/intl_format_locale.dart';
import 'package:flutter_pecha/core/theme/app_colors.dart';
import 'package:flutter_pecha/core/widgets/error_state_widget.dart';
import 'package:flutter_pecha/features/more/domain/entities/practice_day.dart';
import 'package:flutter_pecha/features/more/domain/entities/user_stats.dart';
import 'package:flutter_pecha/features/more/presentation/providers/practice_days_provider.dart';
import 'package:flutter_pecha/features/more/presentation/providers/user_stats_provider.dart';
import 'package:flutter_pecha/features/more/presentation/utils/practice_format.dart';
import 'package:flutter_pecha/features/more/presentation/utils/practice_milestones.dart';
import 'package:flutter_pecha/features/more/presentation/widgets/me_card.dart';
import 'package:flutter_pecha/features/more/presentation/widgets/practice_month_grid.dart';
import 'package:flutter_pecha/features/more/presentation/widgets/practice_year_card.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

/// Every day practiced: a month to browse with what was done on each day, the
/// year at a glance, and milestones.
class MyPracticeScreen extends ConsumerStatefulWidget {
  const MyPracticeScreen({super.key, this.today});

  /// Today, for tests; the device's date otherwise.
  final DateTime? today;

  static void open(BuildContext context) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        settings: const RouteSettings(name: 'my-practice'),
        builder: (_) => const MyPracticeScreen(),
      ),
    );
  }

  @override
  ConsumerState<MyPracticeScreen> createState() => _MyPracticeScreenState();
}

class _MyPracticeScreenState extends ConsumerState<MyPracticeScreen> {
  late final DateTime _today = DateUtils.dateOnly(
    widget.today ?? DateTime.now(),
  );
  late DateTime _month = DateTime(_today.year, _today.month);

  /// The day tapped in [_month], or null for its last practiced day.
  DateTime? _tappedDay;

  void _showMonth(DateTime month) => setState(() {
    _month = month;
    _tappedDay = null;
  });

  PracticeDays? _daysOf(int year) => ref
      .watch(practiceDaysProvider(year))
      .valueOrNull
      ?.fold((_) => null, (days) => days);

  /// Whether there is practice before [_month]. Years load one at a time, so
  /// an earlier year is known from the days in all: more than the loaded years
  /// hold means some are older.
  bool _hasEarlier(PracticeDays days, int activeDays) {
    if (days.days.any((day) => day.date.isBefore(_month))) return true;
    var loaded = 0;
    for (var year = _month.year; year <= _today.year; year++) {
      loaded += _daysOf(year)?.days.length ?? 0;
    }
    return loaded < activeDays;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final stats =
        ref
            .watch(userStatsFutureProvider)
            .valueOrNull
            ?.fold((_) => null, (stats) => stats) ??
        UserStats.empty;
    final daysAsync = ref.watch(practiceDaysProvider(_month.year));
    final days = _daysOf(_month.year);
    final milestones = practiceMilestones(stats);

    return Scaffold(
      appBar: AppBar(
        scrolledUnderElevation: 0,
        titleSpacing: 0,
        title: Text(l10n.me_my_practice),
        leading: IconButton(
          tooltip: MaterialLocalizations.of(context).backButtonTooltip,
          onPressed: () => Navigator.of(context).pop(),
          icon: const Icon(AppAssets.arrowLeft),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 32),
        children: [
          MeCard(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _MonthHeader(
                  month: _month,
                  days: days?.ofMonth(_month),
                  onPrevious:
                      days != null && _hasEarlier(days, stats.activeDays)
                          ? () => _showMonth(
                            DateTime(_month.year, _month.month - 1),
                          )
                          : null,
                  onNext:
                      _month.isBefore(DateTime(_today.year, _today.month))
                          ? () => _showMonth(
                            DateTime(_month.year, _month.month + 1),
                          )
                          : null,
                ),
                const SizedBox(height: 16),
                if (days != null)
                  ..._monthBody(days.ofMonth(_month))
                else if (daysAsync.isLoading)
                  const SizedBox(
                    height: 264,
                    child: Center(child: CircularProgressIndicator()),
                  )
                else
                  ErrorStateWidget(
                    error:
                        daysAsync.error ??
                        daysAsync.requireValue.fold(
                          (failure) => failure,
                          (_) => StateError('No practice days'),
                        ),
                    onRetry:
                        () => ref.invalidate(practiceDaysProvider(_month.year)),
                  ),
              ],
            ),
          ),
          if (days != null && days.days.isNotEmpty) ...[
            const SizedBox(height: 12),
            PracticeYearCard(
              days: days,
              selected: _month,
              today: _today,
              onMonthTap: _showMonth,
            ),
          ],
          if (milestones.isNotEmpty) ...[
            const SizedBox(height: 12),
            _MilestonesCard(milestones: milestones),
          ],
        ],
      ),
    );
  }

  List<Widget> _monthBody(List<PracticeDay> days) {
    final selected = _tappedDay ?? days.lastOrNull?.date;
    final matches = days.where((day) => day.date == selected);

    return [
      PracticeMonthGrid(
        month: _month,
        practiced: {for (final day in days) day.date},
        today: _today,
        selected: selected,
        onDayTap: (day) => setState(() => _tappedDay = day),
      ),
      if (selected != null) ...[
        const SizedBox(height: 20),
        _DayDetails(date: selected, day: matches.firstOrNull),
      ],
    ];
  }
}

class _MonthHeader extends StatelessWidget {
  const _MonthHeader({
    required this.month,
    required this.days,
    required this.onPrevious,
    required this.onNext,
  });

  final DateTime month;

  /// Null until the month is loaded.
  final List<PracticeDay>? days;
  final VoidCallback? onPrevious;
  final VoidCallback? onNext;

  String? _summary(BuildContext context) {
    final days = this.days;
    if (days == null) return null;
    final l10n = context.l10n;
    final timerMs = days.fold(0, (sum, day) => sum + day.timerMs);
    final mantras = days.fold(0, (sum, day) => sum + day.accumulated);
    return [
      l10n.group_event_duration_days(days.length),
      if (timerMs > 0) formatPracticeTime(context, timerMs),
      if (mantras > 0)
        l10n.me_mantras_count(formatPracticeCount(context, mantras)),
    ].join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final material = MaterialLocalizations.of(context);
    final textTheme = Theme.of(context).textTheme;

    return Column(
      children: [
        Row(
          children: [
            Transform.translate(
              offset: const Offset(-12, 0),
              child: IconButton(
                tooltip: material.previousMonthTooltip,
                onPressed: onPrevious,
                icon: const Icon(AppAssets.caretLeft, size: 20),
              ),
            ),
            Expanded(
              child: Semantics(
                header: true,
                child: Text(
                  DateFormat.yMMMM(intlFormatLocaleOf(context)).format(month),
                  textAlign: TextAlign.center,
                  style: meTextStyle(
                    context,
                    textTheme.titleMedium,
                    size: 17,
                    weight: FontWeight.w600,
                  ),
                ),
              ),
            ),
            Transform.translate(
              offset: const Offset(12, 0),
              child: IconButton(
                tooltip: material.nextMonthTooltip,
                onPressed: onNext,
                icon: const Icon(AppAssets.caretRight, size: 20),
              ),
            ),
          ],
        ),
        Text(
          // Holds its line while the month loads.
          _summary(context) ?? '',
          textAlign: TextAlign.center,
          strutStyle: context.tibetanStrutStyle(13),
          style: meTextStyle(
            context,
            textTheme.bodySmall,
            size: 13,
            color: meSecondaryTextColor(context),
          ),
        ),
      ],
    );
  }
}

/// What was done on [date]; [day] is null when the streak doesn't count it.
class _DayDetails extends StatelessWidget {
  const _DayDetails({required this.date, required this.day});

  final DateTime date;
  final PracticeDay? day;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final day = this.day;
    final textTheme = Theme.of(context).textTheme;
    final amounts = [
      if (day != null) ...[
        if (day.timerMs > 0)
          (l10n.me_meditation_time, formatPracticeTime(context, day.timerMs)),
        if (day.accumulated > 0)
          (
            l10n.me_mantras_counted,
            formatPracticeCount(context, day.accumulated),
          ),
        if (day.recitationsCompleted > 0)
          (
            l10n.me_recitations_finished,
            formatPracticeCount(context, day.recitationsCompleted),
          ),
        if (day.planDaysCompleted > 0)
          (
            l10n.me_plan_days_completed,
            formatPracticeCount(context, day.planDaysCompleted),
          ),
      ],
    ];

    return Semantics(
      liveRegion: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            DateFormat.MMMMd(intlFormatLocaleOf(context)).format(date),
            style: meTextStyle(
              context,
              textTheme.titleMedium,
              size: 16,
              weight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 8),
          if (amounts.isEmpty)
            Text(
              day == null ? l10n.me_day_no_practice : l10n.me_day_opened_only,
              strutStyle: context.tibetanStrutStyle(14),
              style: meTextStyle(
                context,
                textTheme.bodyMedium,
                size: 14,
                color: meSecondaryTextColor(context),
              ),
            ),
          for (final (label, value) in amounts)
            _LabelValue(label: label, value: value),
        ],
      ),
    );
  }
}

class _MilestonesCard extends StatelessWidget {
  const _MilestonesCard({required this.milestones});

  final List<PracticeMilestone> milestones;

  String _label(BuildContext context, PracticeMilestone milestone) {
    final l10n = context.l10n;
    return switch (milestone.kind) {
      PracticeMilestoneKind.streak => l10n.me_day_streak(milestone.target),
      PracticeMilestoneKind.mantras => l10n.me_mantras_count(
        formatPracticeCount(context, milestone.target),
      ),
      PracticeMilestoneKind.meditation => l10n.me_milestone_hours(
        milestone.target,
      ),
    };
  }

  String _value(BuildContext context, PracticeMilestone milestone) {
    final l10n = context.l10n;
    if (milestone.isReached) return l10n.me_milestone_reached;
    return l10n.me_milestone_to_go(switch (milestone.kind) {
      PracticeMilestoneKind.streak => l10n.group_event_duration_days(
        milestone.remaining,
      ),
      PracticeMilestoneKind.mantras => formatPracticeCount(
        context,
        milestone.remaining,
      ),
      PracticeMilestoneKind.meditation => formatPracticeTime(
        context,
        milestone.remaining,
      ),
    });
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return MeCard(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            child: Text(
              context.l10n.me_milestones,
              strutStyle: context.tibetanStrutStyle(16, compact: true),
              style: meTextStyle(
                context,
                Theme.of(context).textTheme.titleMedium,
                size: 16,
                weight: FontWeight.w600,
              ),
            ),
          ),
          const SizedBox(height: 4),
          for (final milestone in milestones)
            _LabelValue(
              label: _label(context, milestone),
              value: _value(context, milestone),
              quiet: true,
              trailing:
                  milestone.isReached
                      ? Icon(
                        AppAssets.check,
                        size: 16,
                        color:
                            isDark ? AppColors.successDark : AppColors.success,
                      )
                      : null,
            ),
        ],
      ),
    );
  }
}

class _LabelValue extends StatelessWidget {
  const _LabelValue({
    required this.label,
    required this.value,
    this.quiet = false,
    this.trailing,
  });

  final String label;
  final String value;

  /// The label leads and the value is secondary.
  final bool quiet;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final strut = context.tibetanStrutStyle(15, compact: true);
    final style = meTextStyle(
      context,
      Theme.of(context).textTheme.bodyLarge,
      size: 15,
    );
    final secondary = style?.copyWith(
      fontSize: 14,
      color: meSecondaryTextColor(context),
    );

    return Container(
      constraints: BoxConstraints(minHeight: quiet ? 48 : 30),
      alignment: AlignmentDirectional.centerStart,
      child: SizedBox(
        width: double.infinity,
        child: MeSpread(
          label: Text(label, strutStyle: strut, style: style),
          value: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: Text(
                  value,
                  strutStyle: strut,
                  style:
                      quiet
                          ? secondary
                          : style?.copyWith(
                            fontWeight: FontWeight.w600,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                ),
              ),
              if (trailing != null) ...[const SizedBox(width: 8), trailing!],
            ],
          ),
        ),
      ),
    );
  }
}
