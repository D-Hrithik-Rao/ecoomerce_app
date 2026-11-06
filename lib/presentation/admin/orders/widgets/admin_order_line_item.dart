import 'package:babli_fashion/common/helper/images/image_display.dart';
import 'package:babli_fashion/core/configs/theme/theme_extensions.dart';
import 'package:babli_fashion/domain/order/entities/product_ordered.dart';
import 'package:babli_fashion/presentation/admin/helpers/admin_format.dart';
import 'package:flutter/material.dart';

import 'admin_network_thumbnail.dart';

/// A product line of an order: image, title, color and size, quantity times
/// the list price, and the line total stored at checkout (discount-aware).
class AdminOrderLineItem extends StatelessWidget {
  final ProductOrderedEntity item;
  const AdminOrderLineItem({required this.item, super.key});

  @override
  Widget build(BuildContext context) {
    var palette = context.palette;
    var mutedStyle = TextStyle(color: palette.textMuted, fontSize: 12);
    var image = item.productImage.trim();
    var details = [
      if (item.productColor.trim().isNotEmpty) 'Color: ${item.productColor.trim()}',
      if (item.productSize.trim().isNotEmpty) 'Size: ${item.productSize.trim()}',
    ].join(' · ');
    var listTotal = item.productPrice * item.productQuantity;
    var discounted = item.totalPrice < listTotal - 0.009;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AdminNetworkThumbnail(
          imageUrl: image.isEmpty ? '' : ImageDisplayHelper.generateProductImageURL(image),
          placeholderIcon: Icons.checkroom_outlined,
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                item.productTitle.trim().isEmpty ? 'Untitled product' : item.productTitle.trim(),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: palette.textPrimary, fontWeight: FontWeight.w600),
              ),
              if (details.isNotEmpty) ...[
                const SizedBox(height: 2),
                Text(details, style: mutedStyle),
              ],
              const SizedBox(height: 2),
              Text(
                '${item.productQuantity} × ${AdminFormat.currency(item.productPrice)}',
                style: mutedStyle,
              ),
            ],
          ),
        ),
        const SizedBox(width: 12),
        Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Text(
              AdminFormat.currency(item.totalPrice),
              style: TextStyle(color: palette.textPrimary, fontWeight: FontWeight.w700),
            ),
            if (discounted) ...[
              const SizedBox(height: 2),
              Text(
                AdminFormat.currency(listTotal),
                style: mutedStyle.copyWith(decoration: TextDecoration.lineThrough),
              ),
              Text('Discounted', style: mutedStyle),
            ],
          ],
        ),
      ],
    );
  }
}
