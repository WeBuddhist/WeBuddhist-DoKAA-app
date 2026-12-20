import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_pecha/core/brand/brand.dart';

/// The brand's logo: its image (`BRAND_LOGO_ASSET`), or, when a brand has
/// none, the app name's first letter in a circle of the main colour.
class BrandLogo extends StatelessWidget {
  const BrandLogo({
    super.key,
    this.width,
    this.height,
    this.fit,
    this.errorBuilder,
  });

  final double? width;
  final double? height;
  final BoxFit? fit;
  final ImageErrorWidgetBuilder? errorBuilder;

  @override
  Widget build(BuildContext context) {
    if (Brand.logoAsset.isNotEmpty) {
      return Image.asset(
        Brand.logoAsset,
        width: width,
        height: height,
        fit: fit,
        errorBuilder: errorBuilder,
      );
    }

    final scheme = Theme.of(context).colorScheme;
    final w = width, h = height;
    final diameter = w != null && h != null ? math.min(w, h) : (w ?? h ?? 48);
    final name = Brand.appName.trim();
    final initial = name.isEmpty ? '' : name.characters.first.toUpperCase();
    return SizedBox(
      width: w ?? diameter,
      height: h ?? diameter,
      child: Center(
        child: Container(
          width: diameter,
          height: diameter,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: scheme.primary,
            shape: BoxShape.circle,
          ),
          child: Text(
            initial,
            style: TextStyle(
              color: scheme.onPrimary,
              fontSize: diameter / 2,
              fontWeight: FontWeight.w600,
              height: 1,
            ),
          ),
        ),
      ),
    );
  }
}
