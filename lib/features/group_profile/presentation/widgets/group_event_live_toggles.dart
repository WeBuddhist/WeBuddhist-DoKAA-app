import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_pecha/core/constants/app_assets.dart';
import 'package:flutter_pecha/core/constants/app_config.dart';
import 'package:flutter_pecha/core/extensions/context_ext.dart';
import 'package:flutter_pecha/core/theme/app_colors.dart';
import 'package:flutter_pecha/core/widgets/live_indicators.dart';
import 'package:flutter_pecha/core/theme/font_config.dart';
import 'package:flutter_pecha/features/group_profile/presentation/utils/group_event_live_utils.dart';
import 'package:flutter_pecha/features/reader/presentation/style/reader_fonts.dart';

/// The live top bar, used as an AppBar title with no leading or actions:
/// [start] (back, Replays) at the start, [toggle] centered on the screen and
/// [end] (the language pill) at the end. Without [end] the toggle takes the
/// end itself. The toggle stays put when the language name changes width.
/// It moves aside only when the pill would otherwise run into it, and the
/// pill's name is cut short only when even that leaves too little room.
class GroupEventLiveBar extends StatelessWidget {
  final List<Widget> start;
  final Widget toggle;
  final Widget? end;

  /// The bar's height: the live event pages use a slim 40 (#1378).
  final double height;

  const GroupEventLiveBar({
    super.key,
    required this.start,
    required this.toggle,
    this.end,
    this.height = kToolbarHeight,
  });

  @override
  Widget build(BuildContext context) {
    // An AppBar title is laid out with unbounded height.
    return SizedBox(
      height: height,
      child: CustomMultiChildLayout(
        delegate: _LiveBarLayout(Directionality.of(context)),
        children: [
          LayoutId(
            id: _LiveBarSlot.start,
            child: Row(mainAxisSize: MainAxisSize.min, children: start),
          ),
          LayoutId(id: _LiveBarSlot.toggle, child: toggle),
          if (end != null)
            LayoutId(
              id: _LiveBarSlot.end,
              child: Padding(
                padding: const EdgeInsetsDirectional.only(
                  end: _LiveBarLayout.endInset,
                ),
                child: end,
              ),
            ),
        ],
      ),
    );
  }
}

enum _LiveBarSlot { start, toggle, end }

class _LiveBarLayout extends MultiChildLayoutDelegate {
  final TextDirection textDirection;

  _LiveBarLayout(this.textDirection);

  static const double _gap = 8;

  /// Space after whatever sits at the end: the pill, or the toggle alone.
  static const double endInset = 12;

  @override
  void performLayout(Size size) {
    final startSize = layoutChild(
      _LiveBarSlot.start,
      BoxConstraints(
        maxWidth: size.width,
        minHeight: size.height,
        maxHeight: size.height,
      ),
    );
    final toggleSize = layoutChild(
      _LiveBarSlot.toggle,
      BoxConstraints.loose(size),
    );
    // The end gets what is left with the toggle pushed against the start;
    // the toggle keeps its own width.
    Size? endSize;
    if (hasChild(_LiveBarSlot.end)) {
      final room = math.max(
        size.width - startSize.width - toggleSize.width - _gap * 2,
        0.0,
      );
      endSize = layoutChild(
        _LiveBarSlot.end,
        BoxConstraints(maxWidth: room, maxHeight: size.height),
      );
    }
    final endRoom = endSize == null ? 0.0 : endSize.width + _gap;
    final lowest = startSize.width + _gap;
    final highest = math.max(
      lowest,
      size.width - endRoom - toggleSize.width,
    );
    // Centered beside the language pill; at the end when there is none.
    final toggleX = (endSize == null
            ? size.width - endInset - toggleSize.width
            : (size.width - toggleSize.width) / 2)
        .clamp(lowest, highest);

    void place(_LiveBarSlot slot, double x, Size child) {
      final left = textDirection == TextDirection.rtl
          ? size.width - x - child.width
          : x;
      positionChild(slot, Offset(left, (size.height - child.height) / 2));
    }

    place(_LiveBarSlot.start, 0, startSize);
    place(_LiveBarSlot.toggle, toggleX, toggleSize);
    if (endSize != null) {
      place(_LiveBarSlot.end, size.width - endSize.width, endSize);
    }
  }

  @override
  bool shouldRelayout(_LiveBarLayout oldDelegate) =>
      textDirection != oldDelegate.textDirection;
}

/// Video / audio-only switch for the event live stream.
class GroupEventMediaToggle extends StatelessWidget {
  final bool audioOnly;
  final ValueChanged<bool> onChanged;

  const GroupEventMediaToggle({
    super.key,
    required this.audioOnly,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return _PillSegments(
      selectedIndex: audioOnly ? 1 : 0,
      onSelected: (index) => onChanged(index == 1),
      segments: [
        _Segment(
          icon: AppAssets.monitorPlay,
          tooltip: context.l10n.event_live_video_mode,
        ),
        _Segment(
          icon: AppAssets.headphones,
          tooltip: context.l10n.event_live_audio_mode,
        ),
      ],
    );
  }
}

/// Stream language pill for the live top bar: the current language and a
/// caret. Tapping it opens a menu of [languages] 4px below, right-aligned,
/// over a scrim that leaves the bar itself clear. The screens hide it when
/// the event streams in one language only.
class GroupEventLanguageDropdown extends StatefulWidget {
  final String language;
  final List<String> languages;
  final ValueChanged<String> onChanged;

  /// Those of [languages] streaming live now, marked with a live dot.
  final Set<String> liveLanguages;

  const GroupEventLanguageDropdown({
    super.key,
    required this.language,
    required this.languages,
    required this.onChanged,
    this.liveLanguages = const {},
  });

  @override
  State<GroupEventLanguageDropdown> createState() =>
      _GroupEventLanguageDropdownState();
}

class _GroupEventLanguageDropdownState
    extends State<GroupEventLanguageDropdown> {
  /// The menu while it is open.
  _LanguageMenuRoute? _menu;
  Size? _windowSize;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final size = MediaQuery.sizeOf(context);
    // The menu is placed once, against the pill. When the window changes size
    // the pill moves away from under it.
    if (_windowSize != null && _windowSize != size) _closeMenu();
    _windowSize = size;
  }

  @override
  void dispose() {
    // The pill goes when the stream is down to one language; a menu left
    // behind would have nobody to report to.
    _closeMenu();
    super.dispose();
  }

  /// After the frame: routes cannot change while the tree is being built.
  void _closeMenu() {
    final menu = _menu;
    if (menu == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (menu.isActive) menu.navigator?.removeRoute(menu);
    });
  }

  Future<void> _openMenu() async {
    final navigator = Navigator.of(context);
    final trigger = context.findRenderObject() as RenderBox?;
    final overlay = navigator.overlay?.context.findRenderObject() as RenderBox?;
    if (trigger == null || overlay == null) return;
    final anchor =
        trigger.localToGlobal(Offset.zero, ancestor: overlay) & trigger.size;
    // The scrim starts under the app bar, so the bar stays readable.
    final appBarState = context.findAncestorStateOfType<State<AppBar>>();
    final bar = appBarState?.context.findRenderObject() as RenderBox?;
    final scrimTop = bar == null
        ? anchor.bottom
        : bar.localToGlobal(Offset.zero, ancestor: overlay).dy +
              bar.size.height;

    final menu = _LanguageMenuRoute(
      anchor: anchor,
      scrimTop: scrimTop,
      overlaySize: overlay.size,
      languages: widget.languages,
      liveLanguages: widget.liveLanguages,
      selected: widget.language,
      barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
    );
    setState(() => _menu = menu);
    final picked = await navigator.push<String>(menu);
    if (!mounted) return;
    setState(() => _menu = null);
    if (picked != null && picked != widget.language) widget.onChanged(picked);
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final textColor = isDark
        ? AppColors.textPrimaryDark
        : AppColors.textPrimary;
    return Semantics(
      button: true,
      label: context.l10n.select_language,
      value: GroupEventLiveUtils.menuLabel(widget.language),
      child: Tooltip(
        message: context.l10n.select_language,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: _openMenu,
          // The pill is drawn 32px tall inside a 44px hit area, as wide as
          // its content.
          child: SizedBox(
            height: 44,
            child: Center(
              widthFactor: 1,
              child: Container(
                height: 32,
                padding: const EdgeInsetsDirectional.only(start: 10, end: 10),
                decoration: BoxDecoration(
                  color: isDark
                      ? AppColors.surfaceVariantDark
                      : AppColors.grey100,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Marks the pill as the language picker.
                    Icon(AppAssets.globe, size: 18, color: textColor),
                    const SizedBox(width: 6),
                    // Cut short with an ellipsis on a bar too narrow for it.
                    Flexible(
                      child: _LanguageLabel(
                        code: widget.language,
                        text: GroupEventLiveUtils.menuLabel(widget.language),
                        color: textColor,
                      ),
                    ),
                    const SizedBox(width: 4),
                    Icon(
                      _menu != null ? AppAssets.caretUp : AppAssets.caretDown,
                      size: 16,
                      color: textColor,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A language name in the menu's type: Source Serif 16/20 for Latin and
/// other scripts, Jomolhari 18/28 for Tibetan, which has no bold.
class _LanguageLabel extends StatelessWidget {
  final String code;
  final String text;
  final Color color;
  final bool selected;

  const _LanguageLabel({
    required this.code,
    required this.text,
    required this.color,
    this.selected = false,
  });

  @override
  Widget build(BuildContext context) {
    final style = AppFontConfig.isTibetanLanguage(code)
        ? TextStyle(
            fontFamily: ReaderFonts.jomolhari.name,
            fontSize: 18,
            height: 28 / 18,
            color: color,
          )
        : TextStyle(
            fontFamily: AppFontConfig.getFontFamily(
              AppConfig.englishLanguageCode,
              FontType.content,
            ),
            fontSize: 16,
            height: 20 / 16,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
            color: color,
          );
    return Text(
      text,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: style,
    );
  }
}

class _LanguageMenuRoute extends PopupRoute<String> {
  final Rect anchor;
  final double scrimTop;
  final Size overlaySize;
  final List<String> languages;
  final Set<String> liveLanguages;
  final String selected;
  @override
  final String barrierLabel;

  _LanguageMenuRoute({
    required this.anchor,
    required this.scrimTop,
    required this.overlaySize,
    required this.languages,
    required this.liveLanguages,
    required this.selected,
    required this.barrierLabel,
  });

  @override
  Color? get barrierColor => null;

  @override
  bool get barrierDismissible => true;

  @override
  Duration get transitionDuration => const Duration(milliseconds: 150);

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) {
    final top = anchor.bottom + 4;
    // Room down to the bottom inset, so every row stays reachable.
    final maxHeight =
        overlaySize.height - top - MediaQuery.paddingOf(context).bottom - 16;
    return FadeTransition(
      opacity: CurvedAnimation(parent: animation, curve: Curves.easeOut),
      child: Stack(
        children: [
          Positioned.fill(
            top: scrimTop,
            child: IgnorePointer(
              child: ColoredBox(color: Colors.black.withValues(alpha: 0.2)),
            ),
          ),
          Positioned(
            top: top,
            right: overlaySize.width - anchor.right,
            child: _LanguageMenu(
              languages: languages,
              liveLanguages: liveLanguages,
              selected: selected,
              maxHeight: maxHeight,
              onSelected: (code) => Navigator.of(context).pop(code),
            ),
          ),
        ],
      ),
    );
  }
}

/// Surface fill, strong stroke, 12px radius and no shadow; 48px rows with a
/// check on the current language and a live dot on each one streaming now.
/// Scrolls past [maxHeight].
class _LanguageMenu extends StatelessWidget {
  final List<String> languages;
  final Set<String> liveLanguages;
  final String selected;
  final double maxHeight;
  final ValueChanged<String> onSelected;

  const _LanguageMenu({
    required this.languages,
    required this.liveLanguages,
    required this.selected,
    required this.maxHeight,
    required this.onSelected,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final textColor = isDark
        ? AppColors.textPrimaryDark
        : AppColors.textPrimary;
    return Material(
      color: isDark ? AppColors.surfaceDark : AppColors.surfaceLight,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: isDark ? AppColors.grey600 : AppColors.grey800),
      ),
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          minWidth: 200,
          maxWidth: 200,
          // At least one row, even on a very short screen.
          maxHeight: maxHeight < 56 ? 56 : maxHeight,
        ),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(4),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final code in languages)
                Semantics(
                  selected: code == selected,
                  value:
                      liveLanguages.contains(code)
                          ? context.l10n.event_live_badge
                          : null,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(8),
                    onTap: () => onSelected(code),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 48),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        child: Row(
                          children: [
                            if (liveLanguages.contains(code)) ...[
                              const LiveDot(),
                              const SizedBox(width: 4),
                            ],
                            Expanded(
                              child: _LanguageLabel(
                                code: code,
                                text: GroupEventLiveUtils.menuLabel(code),
                                color: textColor,
                                selected: code == selected,
                              ),
                            ),
                            if (code == selected) ...[
                              const SizedBox(width: 8),
                              Icon(AppAssets.check, size: 20, color: textColor),
                            ],
                          ],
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

class _Segment {
  final IconData icon;
  final String tooltip;

  const _Segment({required this.icon, required this.tooltip});
}

class _PillSegments extends StatelessWidget {
  final int selectedIndex;
  final List<_Segment> segments;
  final ValueChanged<int> onSelected;

  const _PillSegments({
    required this.selectedIndex,
    required this.segments,
    required this.onSelected,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final trackColor = isDark
        ? AppColors.surfaceVariantDark
        : AppColors.grey100;
    final thumbColor = isDark ? AppColors.grey800 : AppColors.surfaceWhite;
    final activeColor = isDark
        ? AppColors.textPrimaryDark
        : AppColors.textPrimary;
    final inactiveColor = isDark
        ? AppColors.textTertiaryDark
        : AppColors.textSecondary;

    return Container(
      height: 34,
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: trackColor,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < segments.length; i++)
            Tooltip(
              message: segments[i].tooltip,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => onSelected(i),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 150),
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: i == selectedIndex ? thumbColor : Colors.transparent,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Icon(
                    segments[i].icon,
                    size: 18,
                    color: i == selectedIndex ? activeColor : inactiveColor,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
