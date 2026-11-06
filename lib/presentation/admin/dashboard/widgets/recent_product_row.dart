import 'package:babli_fashion/common/helper/images/image_display.dart';
import 'package:babli_fashion/core/configs/theme/theme_extensions.dart';
import 'package:babli_fashion/core/constants/admin_config.dart';
import 'package:babli_fashion/domain/product/entities/product.dart';
import 'package:babli_fashion/presentation/admin/helpers/admin_format.dart';
import 'package:babli_fashion/presentation/admin/orders/widgets/admin_network_thumbnail.dart';
import 'package:babli_fashion/presentation/admin/widgets/status_chips.dart';
import 'package:flutter/material.dart';

/// A recently added product on the overview: cover image, title, date added,
/// price (with the list price struck through when discounted) and archived /
/// stock warnings.
class RecentProductRow extends StatelessWidget {
  final ProductEntity product;
  final VoidCallback ? onTap;

  const RecentProductRow({
    required this.product,
    this.onTap,
    super.key
  });

  @override
  Widget build(BuildContext context) {
    var palette = context.palette;
    var mutedStyle = TextStyle(color: palette.textMuted, fontSize: 12);
    var cover = product.images.isEmpty ? '' : product.images.first.trim();
    var discounted = product.discountedPrice > 0 && product.discountedPrice < product.price;
    var stock = product.stock;
    var badges = <Widget>[
      if (product.archived) StatusPill(label: 'Archived', color: palette.textMuted),
      if (stock != null && stock <= 0) StatusPill(label: 'Out of stock', color: palette.danger),
      if (stock != null && stock > 0 && stock <= AdminConfig.lowStockThreshold)
        StatusPill(label: 'Low stock · $stock', color: palette.warning),
    ];

    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Row(
          children: [
            AdminNetworkThumbnail(
              imageUrl: cover.isEmpty ? '' : ImageDisplayHelper.generateProductImageURL(cover),
              size: 48,
              placeholderIcon: Icons.checkroom_outlined,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    product.title.trim().isEmpty ? 'Untitled product' : product.title.trim(),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: palette.textPrimary, fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 2),
                  Text('Added ${AdminFormat.date(product.createdDate.toDate())}', style: mutedStyle),
                  if (badges.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Wrap(spacing: 6, runSpacing: 4, children: badges),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 12),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  AdminFormat.currency(discounted ? product.discountedPrice : product.price),
                  style: TextStyle(color: palette.textPrimary, fontWeight: FontWeight.w700),
                ),
                if (discounted)
                  Text(
                    AdminFormat.currency(product.price),
                    style: mutedStyle.copyWith(decoration: TextDecoration.lineThrough),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
