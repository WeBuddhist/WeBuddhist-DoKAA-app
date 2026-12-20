import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_pecha/core/brand/brand.dart';
import 'package:flutter_pecha/core/config/router/app_routes.dart';
import 'package:flutter_pecha/core/constants/app_assets.dart';
import 'package:flutter_pecha/core/constants/app_config.dart';
import 'package:flutter_pecha/core/extensions/context_ext.dart';
import 'package:flutter_pecha/core/theme/font_config.dart';
import 'package:flutter_pecha/core/l10n/generated/app_localizations.dart';
import 'package:flutter_pecha/features/home/presentation/providers/streak_provider.dart';
import 'package:flutter_pecha/features/home/presentation/widgets/home_chat_button.dart';
import 'package:flutter_pecha/features/more/presentation/providers/user_stats_provider.dart';
import 'package:flutter_pecha/features/more/presentation/widgets/streak_share_sheet.dart';
import 'package:flutter_pecha/shared/utils/helper_functions.dart';
import 'package:flutter_pecha/shared/widgets/main_tab_app_bar.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

/// Home tab app bar with greeting and quick actions.
class HomeTabAppBar extends ConsumerWidget implements PreferredSizeWidget {
  const HomeTabAppBar({
    super.key,
    required this.toolbarHeight,
    required this.firstName,
  });

  final double toolbarHeight;
  final String? firstName;

  static const double tibetanGreetingTopPadding = 6;
  // Shorter than the default bar so the event badge sits closer to the greeting.
  static const double _toolbarHeight = 44;
  // Streak, calendar and chat, plus the trailing gap; less the 48 of each
  // icon the brand leaves out.
  static const double _actionsReserveWidth =
      196 - (Brand.featureCalendar ? 0 : 48) - (Brand.featureChat ? 0 : 48);
  static const double _tibetanNameLineSpacing = 2;
  // A very long name wraps onto this many lines, as in the home header design.
  static const int _maxGreetingLines = 3;
  // AppBar clamps the title scale. Measure with the same cap.
  static const double _titleMaxTextScale = 1.34;

  static double _greetingMaxWidth(BuildContext context) {
    final width =
        MediaQuery.sizeOf(context).width -
        MainTabAppBar.titleSpacing -
        _actionsReserveWidth;
    return width < 0 ? 0 : width;
  }

  static String? _wrappedDisplayName(String? firstName) {
    if (firstName == null || firstName.isEmpty) return null;
    return withDisplayLineBreakOpportunities(firstName);
  }

  static double _tibetanSingleNameToolbarHeight(BuildContext context) {
    final fontSize = getLocalizedFontSize(AppTextSize.body);
    final lineHeightPx = fontSize * AppFontConfig.tibetanCompactLineHeight;
    return tibetanGreetingTopPadding +
        lineHeightPx +
        _tibetanNameLineSpacing +
        lineHeightPx;
  }

  static double _singleLineToolbarHeight(
    BuildContext context,
    String? firstName,
  ) {
    final hasName = firstName?.isNotEmpty ?? false;
    if (context.isTibetanLocale && hasName) {
      return _tibetanSingleNameToolbarHeight(context);
    }
    return _toolbarHeight;
  }

  /// Height for [firstName]. One line keeps today's bar height, so the gap
  /// under a short name stays put. Wrapped lines add only their own height.
  static double toolbarHeightFor({
    required BuildContext context,
    required String? firstName,
  }) {
    final displayName = _wrappedDisplayName(firstName);
    final singleLineHeight = _singleLineToolbarHeight(context, firstName);
    if (displayName == null) return singleLineHeight;

    final text =
        context.isTibetanLocale
            ? displayName
            : '${AppLocalizations.of(context)!.home_hello_prefix}$displayName';
    final wrapped = _textBlock(
      context,
      text: text,
      maxLines: _maxGreetingLines,
    );
    if (wrapped.lines <= 1) return singleLineHeight;

    final oneLine = _textBlock(context, text: text, maxLines: 1);
    return singleLineHeight + (wrapped.height - oneLine.height);
  }

  static ({double height, int lines}) _textBlock(
    BuildContext context, {
    required String text,
    required int maxLines,
  }) {
    final isTibetan = context.isTibetanLocale;
    final fontSize = getLocalizedFontSize(
      isTibetan ? AppTextSize.body : AppTextSize.title,
    );
    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: MainTabAppBar.titleStyle(
          context,
        ).copyWith(fontSize: fontSize),
      ),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(
        context,
      ).clamp(maxScaleFactor: _titleMaxTextScale),
      locale: Localizations.localeOf(context),
      maxLines: maxLines,
      ellipsis: '\u2026',
      strutStyle: context.tibetanStrutStyle(fontSize, compact: true),
      textHeightBehavior: DefaultTextHeightBehavior.maybeOf(context),
    )..layout(maxWidth: _greetingMaxWidth(context));
    final block = (
      height: painter.height,
      lines: painter.computeLineMetrics().length,
    );
    painter.dispose();
    return block;
  }

  @override
  Size get preferredSize => Size.fromHeight(toolbarHeight);

  /// Keeps calendar and streak on the first line when the name wraps.
  Widget _pinToFirstLine(BuildContext context, Widget child) {
    final anchorHeight = _singleLineToolbarHeight(context, firstName);
    if ((toolbarHeight - anchorHeight).abs() < 0.5) return child;
    return SizedBox(
      height: toolbarHeight,
      child: Align(
        alignment: Alignment.topCenter,
        child: SizedBox(
          height: anchorHeight,
          child: Center(child: child),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final streakCount = ref
        .watch(streakFutureProvider)
        .maybeWhen(
          data: (either) => either.getOrElse((_) => 0),
          orElse: () => 0,
        );

    return MainTabAppBar(
      toolbarHeight: toolbarHeight,
      titleWidget: _Greeting(
        firstName: firstName,
        maxWidth: _greetingMaxWidth(context),
      ),
      actions: [
        _pinToFirstLine(context, _StreakBadge(count: streakCount)),
        if (Brand.featureCalendar)
          _pinToFirstLine(
            context,
            IconButton(
              onPressed: () => context.push(AppRoutes.calendar),
              icon: Icon(
                AppAssets.calendarDots,
                size: 24,
                color: Theme.of(context).colorScheme.onSurface,
              ),
            ),
          ),
        if (Brand.featureChat) _pinToFirstLine(context, const HomeChatButton()),
        const SizedBox(width: 8),
      ],
    );
  }
}

class _Greeting extends StatelessWidget {
  const _Greeting({required this.firstName, required this.maxWidth});

  final String? firstName;
  final double maxWidth;

  @override
  Widget build(BuildContext context) {
    final localizations = AppLocalizations.of(context)!;
    final colorScheme = Theme.of(context).colorScheme;
    final greetingFontSize = getLocalizedFontSize(
      context.isTibetanLocale ? AppTextSize.body : AppTextSize.title,
    );
    final greetingStyle = MainTabAppBar.titleStyle(
      context,
    ).copyWith(color: colorScheme.onSurface, fontSize: greetingFontSize);
    final strutStyle = context.tibetanStrutStyle(
      greetingFontSize,
      compact: true,
    );
    final displayName = HomeTabAppBar._wrappedDisplayName(firstName);

    final Widget greetingContent;
    if (context.isTibetanLocale) {
      greetingContent = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            localizations.home_hello_prefix.trim(),
            style: greetingStyle,
            strutStyle: strutStyle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          if (displayName != null) ...[
            const SizedBox(height: 2),
            Text(
              displayName,
              style: greetingStyle,
              strutStyle: strutStyle,
              softWrap: true,
              maxLines: HomeTabAppBar._maxGreetingLines,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ],
      );
    } else {
      final greeting =
          displayName != null
              ? '${localizations.home_hello_prefix}$displayName'
              : localizations.home_hello_prefix.trim();
      greetingContent = Text(
        greeting,
        style: greetingStyle,
        strutStyle: strutStyle,
        softWrap: true,
        maxLines: HomeTabAppBar._maxGreetingLines,
        overflow: TextOverflow.ellipsis,
      );
    }

    return SizedBox(
      width: maxWidth,
      child: Padding(
        padding: EdgeInsets.only(
          top:
              context.isTibetanLocale
                  ? HomeTabAppBar.tibetanGreetingTopPadding
                  : 0,
        ),
        child: greetingContent,
      ),
    );
  }
}

class _StreakBadge extends ConsumerStatefulWidget {
  const _StreakBadge({required this.count});

  final int count;

  @override
  ConsumerState<_StreakBadge> createState() => _StreakBadgeState();
}

class _StreakBadgeState extends ConsumerState<_StreakBadge> {
  static const _flameColor = Color(0xFFE8630A);
  bool _isOpening = false;

  Future<void> _onStreakTap() async {
    if (_isOpening) return;

    setState(() => _isOpening = true);

    try {
      final either = await ref.read(userStatsFutureProvider.future);
      if (!mounted) return;

      either.fold(
        (_) {},
        (stats) => showStreakShareSheet(context, stats.streak),
      );
    } finally {
      if (mounted) setState(() => _isOpening = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return IconButton(
      onPressed: _onStreakTap,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
      icon: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(AppAssets.flame, size: 24, color: _flameColor),
          const SizedBox(width: 4),
          Text(
            '${widget.count}',
            style: TextStyle(
              fontFamily: getSystemFontFamily(AppConfig.englishLanguageCode),
              fontWeight: FontWeight.w700,
              color: Theme.of(context).colorScheme.onSurface,
              fontSize: 20,
              height: 1,
            ),
          ),
        ],
      ),
    );
  }
}
