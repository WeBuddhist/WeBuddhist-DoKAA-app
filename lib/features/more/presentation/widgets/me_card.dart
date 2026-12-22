import 'package:flutter/material.dart';
import 'package:flutter_pecha/core/constants/app_assets.dart';
import 'package:flutter_pecha/core/extensions/context_ext.dart';
import 'package:flutter_pecha/core/theme/app_colors.dart';

/// Secondary text on the Me page and My practice.
Color meSecondaryTextColor(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark
        ? AppColors.textTertiaryDark
        : AppColors.textSecondary;

/// [base] in the Me page's look: the full ink colour unless [color] is given,
/// and no added letter spacing, which Material puts on body text.
TextStyle? meTextStyle(
  BuildContext context,
  TextStyle? base, {
  required double size,
  FontWeight? weight,
  Color? color,
}) => base?.copyWith(
  fontSize: size,
  fontWeight: weight,
  color: color ?? Theme.of(context).colorScheme.onSurface,
  letterSpacing: 0,
);

/// The white (dark: grey) rounded card the Me page is built from.
class MeCard extends StatelessWidget {
  const MeCard({super.key, required this.child, this.padding});

  final Widget child;
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Material(
      color: isDark ? AppColors.cardDark : AppColors.surfaceWhite,
      borderRadius: BorderRadius.circular(16),
      clipBehavior: Clip.antiAlias,
      child: Padding(padding: padding ?? EdgeInsets.zero, child: child),
    );
  }
}

/// [label] at the start and [value] at the end of a line, or on the next line
/// when large text leaves no room for both.
class MeSpread extends StatelessWidget {
  const MeSpread({super.key, required this.label, required this.value});

  final Widget label;
  final Widget value;

  @override
  Widget build(BuildContext context) => Wrap(
    alignment: WrapAlignment.spaceBetween,
    crossAxisAlignment: WrapCrossAlignment.center,
    spacing: 8,
    children: [label, value],
  );
}

/// Rows in one card, with no lines between them.
class MeRowsCard extends StatelessWidget {
  const MeRowsCard({super.key, required this.rows});

  final List<Widget> rows;

  @override
  Widget build(BuildContext context) => MeCard(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Column(children: rows),
  );
}

/// A label, an optional value at the end, and a caret when it opens something.
class MeRow extends StatelessWidget {
  const MeRow({
    super.key,
    required this.label,
    this.value,
    this.boldValue = false,
    this.leading,
    this.onTap,
  });

  final String label;
  final String? value;

  /// A total the row is about, not a count beside a link.
  final bool boldValue;
  final Widget? leading;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final strut = context.tibetanStrutStyle(15, compact: true);
    final style = meTextStyle(
      context,
      Theme.of(context).textTheme.bodyLarge,
      size: 15,
    );

    final labelText = Text(
      label,
      strutStyle: strut,
      // Rows with an icon are things to do, so they stand out a little.
      style:
          leading == null
              ? style
              : style?.copyWith(fontWeight: FontWeight.w500),
    );

    return InkWell(
      onTap: onTap,
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: leading == null ? 52 : 60),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 12, 8),
          child: Row(
            children: [
              if (leading != null) ...[leading!, const SizedBox(width: 14)],
              Expanded(
                child:
                    value == null
                        ? labelText
                        : MeSpread(
                          label: labelText,
                          value: Text(
                            value!,
                            strutStyle: strut,
                            style: style?.copyWith(
                              fontWeight: boldValue ? FontWeight.w600 : null,
                              color:
                                  boldValue
                                      ? null
                                      : meSecondaryTextColor(context),
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ),
              ),
              // Values line up whether or not the row opens something.
              SizedBox(
                width: 26,
                child:
                    onTap == null
                        ? null
                        : const Align(
                          alignment: Alignment.centerRight,
                          child: Icon(
                            AppAssets.caretRight,
                            size: 18,
                            color: AppColors.grey600,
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
