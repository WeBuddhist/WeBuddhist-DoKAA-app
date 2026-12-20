import 'package:flutter/material.dart';
import 'package:flutter_pecha/core/brand/brand.dart';
import 'package:flutter_pecha/core/constants/app_assets.dart';
import 'package:flutter_pecha/core/extensions/context_ext.dart';
import 'package:flutter_pecha/core/theme/app_colors.dart';
import 'package:flutter_pecha/features/practice/presentation/screens/all_plans_screen.dart';
import 'package:flutter_pecha/features/practice/presentation/screens/all_recitations_screen.dart';
import 'package:flutter_pecha/shared/utils/helper_functions.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class HomeShortcutsRow extends ConsumerWidget {
  const HomeShortcutsRow({super.key, this.onMalaTap, this.onTimerTap});

  final VoidCallback? onMalaTap;
  final VoidCallback? onTimerTap;

  /// Whether the brand has any of the features these tiles open.
  static const bool hasShortcuts =
      Brand.featurePlans ||
      Brand.featurePractice ||
      Brand.featureMala ||
      Brand.featureTimer;

  static const _slotCount = 4;
  static const _horizontalPadding = 12.0;
  static const _itemSpacing = 16.0;
  static const _borderRadius = 16.0;
  static const _iconSize = 26.0;
  static const _contentHorizontalPadding = 6.0;
  static const _contentVerticalPadding = 10.0;
  static const _iconLabelSpacing = 6.0;
  static const _labelFontSize = 14.0;
  static const _labelLineHeight = 1.2;

  void _onPlansTap(BuildContext context) {
    Navigator.of(context).push(
      MaterialPageRoute(
        settings: const RouteSettings(name: 'all-plans'),
        builder: (_) => const AllPlansScreen(),
      ),
    );
  }

  void _onChantsTap(BuildContext context, WidgetRef ref) {
    Navigator.of(context).push(
      MaterialPageRoute(
        settings: const RouteSettings(name: 'all-recitations'),
        builder: (_) => const AllRecitationsScreen(),
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final colorScheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardColor =
        isDark ? colorScheme.surfaceContainerHigh : AppColors.grey100;

    final shortcuts = [
      if (Brand.featurePlans)
        _HomeShortcutItem(
          icon: AppAssets.homeList,
          label: l10n.home_shortcut_plans,
          onTap: () => _onPlansTap(context),
        ),
      if (Brand.featurePractice)
        _HomeShortcutItem(
          icon: AppAssets.homeChants,
          label: l10n.home_chants,
          onTap: () => _onChantsTap(context, ref),
        ),
      if (Brand.featureMala)
        _HomeShortcutItem(
          imageAsset: AppAssets.homeMalaIcon,
          label: l10n.home_mala,
          onTap: onMalaTap,
        ),
      if (Brand.featureTimer)
        _HomeShortcutItem(
          icon: AppAssets.homeTimer,
          label: l10n.home_timer,
          onTap: onTimerTap,
        ),
    ];

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: _horizontalPadding),
      // Always four slots, so tiles keep their size when the brand has some
      // features off; the empty slots go at the end.
      child: Row(
        children: [
          for (var index = 0; index < _slotCount; index++) ...[
            if (index > 0) const SizedBox(width: _itemSpacing),
            Expanded(
              child:
                  index < shortcuts.length
                      ? shortcuts[index].build(context, cardColor)
                      : const SizedBox.shrink(),
            ),
          ],
        ],
      ),
    );
  }
}

class _HomeShortcutItem {
  const _HomeShortcutItem({
    this.icon,
    this.imageAsset,
    required this.label,
    this.onTap,
  }) : assert(
         icon != null || imageAsset != null,
         'Either icon or imageAsset must be provided',
       );

  final IconData? icon;
  final String? imageAsset;
  final String label;
  final VoidCallback? onTap;

  Widget build(BuildContext context, Color cardColor) {
    final colorScheme = Theme.of(context).colorScheme;
    final iconColor = colorScheme.onSurface;

    return Material(
      color: cardColor,
      borderRadius: BorderRadius.circular(HomeShortcutsRow._borderRadius),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: AspectRatio(
          aspectRatio: 1,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final contentWidth =
                  constraints.maxWidth -
                  (HomeShortcutsRow._contentHorizontalPadding * 2);

              return Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: HomeShortcutsRow._contentHorizontalPadding,
                  vertical: HomeShortcutsRow._contentVerticalPadding,
                ),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: SizedBox(
                    width: contentWidth,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _buildIcon(iconColor),
                        const SizedBox(
                          height: HomeShortcutsRow._iconLabelSpacing,
                        ),
                        Text(
                          withTibetanLineBreakOpportunities(label),
                          textAlign: TextAlign.center,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          strutStyle: context.tibetanStrutStyle(
                            HomeShortcutsRow._labelFontSize,
                            compact: true,
                          ),
                          style: TextStyle(
                            fontSize: HomeShortcutsRow._labelFontSize,
                            fontWeight: FontWeight.bold,
                            height: HomeShortcutsRow._labelLineHeight,
                            color: iconColor,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _buildIcon(Color iconColor) {
    if (imageAsset != null) {
      return Image.asset(
        imageAsset!,
        width: HomeShortcutsRow._iconSize,
        height: HomeShortcutsRow._iconSize,
        color: iconColor,
        colorBlendMode: BlendMode.srcIn,
      );
    }

    return Icon(icon, size: HomeShortcutsRow._iconSize, color: iconColor);
  }
}
