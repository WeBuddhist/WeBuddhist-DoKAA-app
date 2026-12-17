import 'package:flutter/material.dart';
import 'package:flutter_pecha/core/extensions/context_ext.dart';

/// The blue tick after a space's name when WeBuddhist staff verified it
/// (`is_verified` on the space). Same rosette and blue as Studio.
class VerifiedTick extends StatelessWidget {
  const VerifiedTick({super.key, this.size = 18});

  final double size;

  /// Studio's tick color (`#1D9BF0`), kept the same in light and dark.
  static const Color color = Color(0xFF1D9BF0);

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: context.l10n.space_verified_badge,
      child: ExcludeSemantics(
        child: Icon(Icons.verified, size: size, color: color),
      ),
    );
  }
}

/// A space's name, followed by [VerifiedTick] when [isVerified]. The name
/// keeps its own ellipsis and the tick stays visible next to it.
class SpaceNameWithTick extends StatelessWidget {
  const SpaceNameWithTick({
    super.key,
    required this.name,
    required this.isVerified,
    this.style,
    this.maxLines = 1,
    this.textAlign,
    this.strutStyle,
    this.tickSize,
    this.mainAxisAlignment = MainAxisAlignment.start,
  });

  final String name;
  final bool isVerified;
  final TextStyle? style;
  final int maxLines;
  final TextAlign? textAlign;
  final StrutStyle? strutStyle;

  /// Defaults to the text's font size.
  final double? tickSize;
  final MainAxisAlignment mainAxisAlignment;

  @override
  Widget build(BuildContext context) {
    final text = Text(
      name,
      style: style,
      strutStyle: strutStyle,
      maxLines: maxLines,
      overflow: TextOverflow.ellipsis,
      textAlign: textAlign,
    );
    if (!isVerified) return text;

    final fontSize =
        style?.fontSize ?? DefaultTextStyle.of(context).style.fontSize ?? 14;
    return Row(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: mainAxisAlignment,
      children: [
        Flexible(child: text),
        const SizedBox(width: 4),
        VerifiedTick(size: tickSize ?? fontSize * 1.1),
      ],
    );
  }
}
