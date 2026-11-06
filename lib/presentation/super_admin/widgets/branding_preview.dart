import 'package:babli_fashion/core/configs/theme/theme_extensions.dart';
import 'package:babli_fashion/domain/super_admin/logic/business_rules.dart';
import 'package:babli_fashion/presentation/admin/widgets/admin_network_image.dart';
import 'package:flutter/material.dart';

/// Round business logo, or the brand color with a store icon when there is
/// no logo.
class BusinessLogo extends StatelessWidget {
  final String url;
  final String color;
  final double size;

  const BusinessLogo({required this.url, required this.color, this.size = 40, super.key});

  @override
  Widget build(BuildContext context) {
    if (url.trim().isNotEmpty) {
      return AdminNetworkImage(url: url, width: size, height: size, shape: BoxShape.circle, placeholderIcon: Icons.storefront_outlined);
    }
    var brand = BusinessRules.parseColor(color) ?? context.palette.secondBackground;
    var onBrand = ThemeData.estimateBrightnessForColor(brand) == Brightness.dark ? Colors.white : Colors.black87;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(color: brand, shape: BoxShape.circle, border: Border.all(color: context.palette.border)),
      child: Icon(Icons.storefront_outlined, size: size * 0.5, color: onBrand),
    );
  }
}

/// Live preview of the store's header and main button with the chosen logo
/// and primary color.
class BrandingPreview extends StatelessWidget {
  final String name;
  final String logoUrl;
  final String primaryColor;

  const BrandingPreview({required this.name, required this.logoUrl, required this.primaryColor, super.key});

  @override
  Widget build(BuildContext context) {
    var palette = context.palette;
    var brand = BusinessRules.parseColor(primaryColor) ?? palette.primary;
    var onBrand = ThemeData.estimateBrightnessForColor(brand) == Brightness.dark ? Colors.white : Colors.black87;
    return Container(
      key: const ValueKey('branding-preview'),
      decoration: BoxDecoration(
        color: palette.background,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: palette.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            color: brand,
            padding: const EdgeInsets.all(14),
            child: Row(
              children: [
                BusinessLogo(url: logoUrl, color: primaryColor, size: 40),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    name.trim().isEmpty ? 'Business name' : name.trim(),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: onBrand, fontSize: 18, fontWeight: FontWeight.w700),
                  ),
                ),
                Icon(Icons.shopping_bag_outlined, color: onBrand),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Store preview', style: TextStyle(color: palette.textMuted, fontSize: 12)),
                const SizedBox(height: 10),
                FilledButton(
                  style: FilledButton.styleFrom(backgroundColor: brand, foregroundColor: onBrand),
                  onPressed: () {},
                  child: const Text('Add to bag'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
