import 'package:babli_fashion/core/configs/theme/theme_extensions.dart';
import 'package:babli_fashion/presentation/admin/widgets/status_chips.dart';
import 'package:flutter/material.dart';

import '../helpers/product_filters.dart';

/// "Out of stock" / "Low (n)" / "n in stock" / "Not tracked".
class StockBadge extends StatelessWidget {
  final int ? stock;

  const StockBadge({required this.stock, super.key});

  @override
  Widget build(BuildContext context) {
    var palette = context.palette;
    switch (stockLevelFor(stock)) {
      case StockLevel.notTracked:
        return StatusPill(label: 'Not tracked', color: palette.textMuted);
      case StockLevel.outOfStock:
        return StatusPill(label: 'Out of stock', color: palette.danger);
      case StockLevel.low:
        return StatusPill(label: 'Low ($stock)', color: palette.warning);
      case StockLevel.inStock:
        return StatusPill(label: '$stock in stock', color: palette.success);
    }
  }
}

/// Marks a product hidden from the store.
class ArchivedBadge extends StatelessWidget {
  const ArchivedBadge({super.key});

  @override
  Widget build(BuildContext context) {
    return StatusPill(label: 'Archived', color: context.palette.iconMuted);
  }
}

/// Round color swatch for product colors. The swatch color is product data;
/// the outline keeps light swatches visible on light backgrounds and dark
/// swatches visible on dark ones.
class ColorSwatchDot extends StatelessWidget {
  final List<int> rgb;
  final double size;

  const ColorSwatchDot({required this.rgb, this.size = 24, super.key});

  @override
  Widget build(BuildContext context) {
    var palette = context.palette;
    var valid = rgb.length == 3;
    int channel(int index) => valid ? rgb[index].clamp(0, 255) : 0;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: valid
          ? Color.fromRGBO(channel(0), channel(1), channel(2), 1)
          : palette.background,
        shape: BoxShape.circle,
        border: Border.all(
          color: context.isDarkMode ? palette.border : palette.outlineStrong,
        ),
      ),
      child: valid
        ? null
        : Icon(Icons.question_mark_rounded, size: size * 0.6, color: palette.iconMuted),
    );
  }
}
