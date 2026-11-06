import 'package:babli_fashion/common/helper/product/price_format.dart';
import 'package:babli_fashion/core/configs/theme/theme_extensions.dart';
import 'package:flutter/material.dart';

// Shared presentation pieces of the store screens: card surfaces, section
// headers, round icon buttons, price/discount labels, the quantity stepper
// and empty states. They only style content; no business logic lives here.

class AppDecor {

  /// White card with a hairline border and a soft shadow (light theme); the
  /// card color alone in dark.
  static BoxDecoration card(BuildContext context, {double radius = 16, Color ? color}) {
    var palette = context.palette;
    return BoxDecoration(
      color: color ?? palette.card,
      borderRadius: BorderRadius.circular(radius),
      border: Border.all(color: palette.divider),
      boxShadow: [
        BoxShadow(color: palette.shadow, blurRadius: 12, offset: const Offset(0, 2)),
      ],
    );
  }

  /// Lavender tile (light) / second background (dark), e.g. behind images.
  static BoxDecoration soft(BuildContext context, {double radius = 16}) {
    return BoxDecoration(
      color: context.palette.secondBackground,
      borderRadius: BorderRadius.circular(radius),
    );
  }
}

/// "Title ........ See All" row above a home section.
class SectionHeader extends StatelessWidget {
  final String title;
  final String ? actionLabel;
  final VoidCallback ? onAction;
  final EdgeInsetsGeometry padding;

  const SectionHeader({
    required this.title,
    this.actionLabel,
    this.onAction,
    this.padding = const EdgeInsets.symmetric(horizontal: 16),
    super.key
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: padding,
      child: Row(
        children: [
          Expanded(
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontWeight: FontWeight.w700,
                fontSize: 18,
                color: context.palette.textEmphasis,
              ),
            ),
          ),
          if (actionLabel != null)
            InkWell(
              onTap: onAction,
              borderRadius: BorderRadius.circular(8),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
                child: Text(
                  actionLabel!,
                  style: TextStyle(
                    fontWeight: FontWeight.w500,
                    fontSize: 14,
                    color: context.isDarkMode ? context.palette.textEmphasis : context.palette.primary,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Round icon button on a card-colored circle, as in the app bars.
class CircleIconButton extends StatelessWidget {
  final Widget icon;
  final VoidCallback ? onPressed;
  final String ? tooltip;
  final double size;
  final Color ? background;

  const CircleIconButton({
    required this.icon,
    this.onPressed,
    this.tooltip,
    this.size = 44,
    this.background,
    super.key
  });

  @override
  Widget build(BuildContext context) {
    var button = Material(
      color: background ?? context.palette.card,
      shape: CircleBorder(side: BorderSide(color: context.palette.divider)),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onPressed,
        child: SizedBox(
          height: size,
          width: size,
          child: Center(child: icon),
        ),
      ),
    );
    return tooltip == null ? button : Tooltip(message: tooltip!, child: button);
  }
}

/// Current price with the struck-through original price when discounted.
class PriceLabel extends StatelessWidget {
  final num price;
  final num discountedPrice;
  final double fontSize;
  final Color ? color;

  const PriceLabel({
    required this.price,
    required this.discountedPrice,
    this.fontSize = 14,
    this.color,
    super.key
  });

  @override
  Widget build(BuildContext context) {
    var discounted = PriceFormat.discountPercent(price, discountedPrice) != null;
    // One line: the original price is the part that gets cut short.
    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.baseline,
      textBaseline: TextBaseline.alphabetic,
      children: [
        Text(
          PriceFormat.rupees(discounted ? discountedPrice : price),
          maxLines: 1,
          style: TextStyle(
            fontWeight: FontWeight.w700,
            fontSize: fontSize,
            color: color ?? context.palette.textEmphasis,
          ),
        ),
        if (discounted) ...[
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              PriceFormat.rupees(price),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: fontSize - 2,
                color: context.palette.textMuted,
                decoration: TextDecoration.lineThrough,
                decorationColor: context.palette.textMuted,
              ),
            ),
          ),
        ],
      ],
    );
  }
}

/// "-40%" pill; nothing when the product has no discount.
class DiscountBadge extends StatelessWidget {
  final num price;
  final num discountedPrice;

  const DiscountBadge({
    required this.price,
    required this.discountedPrice,
    super.key
  });

  @override
  Widget build(BuildContext context) {
    var percent = PriceFormat.discountPercent(price, discountedPrice);
    if (percent == null) return const SizedBox.shrink();
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: context.palette.primary,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        '-$percent%',
        style: TextStyle(
          color: context.palette.onPrimary,
          fontSize: 11,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

/// Outlined "−  1  +" control.
class QuantityStepper extends StatelessWidget {
  final Widget value;
  final VoidCallback onDecrement;
  final VoidCallback onIncrement;
  final double height;

  const QuantityStepper({
    required this.value,
    required this.onDecrement,
    required this.onIncrement,
    this.height = 52,
    super.key
  });

  @override
  Widget build(BuildContext context) {
    var palette = context.palette;
    Widget button(IconData icon, String tooltip, VoidCallback onTap) {
      return IconButton(
        onPressed: onTap,
        tooltip: tooltip,
        icon: Icon(icon, size: 20, color: palette.icon),
        constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
      );
    }

    return Container(
      height: height,
      padding: const EdgeInsets.symmetric(horizontal: 2),
      decoration: BoxDecoration(
        color: palette.card,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: context.isDarkMode ? palette.border : palette.divider),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          button(Icons.remove_rounded, 'Decrease quantity', onDecrement),
          DefaultTextStyle.merge(
            style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16, color: palette.textEmphasis),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 20),
              child: Center(child: value),
            ),
          ),
          button(Icons.add_rounded, 'Increase quantity', onIncrement),
        ],
      ),
    );
  }
}

/// Centered illustration/icon, title, message and an optional action.
class EmptyState extends StatelessWidget {
  final Widget ? art;
  final IconData icon;
  final String title;
  final String ? message;
  final Widget ? action;

  const EmptyState({
    required this.title,
    this.icon = Icons.inbox_outlined,
    this.art,
    this.message,
    this.action,
    super.key
  });

  @override
  Widget build(BuildContext context) {
    var palette = context.palette;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            art ?? Container(
              height: 96,
              width: 96,
              decoration: BoxDecoration(color: palette.primarySoft, shape: BoxShape.circle),
              child: Icon(icon, size: 44, color: context.isDarkMode ? palette.textEmphasis : palette.primary),
            ),
            const SizedBox(height: 24),
            Text(
              title,
              textAlign: TextAlign.center,
              style: TextStyle(fontWeight: FontWeight.w700, fontSize: 18, color: palette.textEmphasis),
            ),
            if (message != null) ...[
              const SizedBox(height: 8),
              Text(
                message!,
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 14, height: 1.4, color: palette.textMuted),
              ),
            ],
            if (action != null) ...[
              const SizedBox(height: 24),
              action!,
            ],
          ],
        ),
      ),
    );
  }
}

/// Loading indicator for a section of a known height.
class SectionLoader extends StatelessWidget {
  final double height;
  const SectionLoader({this.height = 120, super.key});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: height,
      child: const Center(
        child: SizedBox(height: 28, width: 28, child: CircularProgressIndicator(strokeWidth: 2.5)),
      ),
    );
  }
}
