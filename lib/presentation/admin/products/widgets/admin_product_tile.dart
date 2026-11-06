import 'package:babli_fashion/common/helper/images/image_display.dart';
import 'package:babli_fashion/core/configs/theme/theme_extensions.dart';
import 'package:babli_fashion/domain/product/entities/product.dart';
import 'package:babli_fashion/presentation/admin/helpers/admin_format.dart';
import 'package:flutter/material.dart';

import '../helpers/product_filters.dart';
import 'admin_form_theme.dart';
import '../../widgets/admin_network_image.dart';
import 'product_badges.dart';

enum ProductMenuAction {
  edit,
  archive,
  restore,
  delete
}

/// Catalog row: cover image, title, category, SKU, price, stock and archived
/// badges, and an actions menu.
class AdminProductTile extends StatelessWidget {
  final ProductEntity product;
  final String categoryTitle;
  final bool busy;
  final VoidCallback onTap;
  final ValueChanged<ProductMenuAction> onAction;

  const AdminProductTile({
    required this.product,
    required this.categoryTitle,
    required this.busy,
    required this.onTap,
    required this.onAction,
    super.key
  });

  @override
  Widget build(BuildContext context) {
    var palette = context.palette;
    var discounted = hasDiscount(product);
    var title = product.title.trim().isEmpty ? 'Untitled product' : product.title.trim();
    var sku = product.sku.trim();
    var category = categoryTitle.trim();
    var gender = genderLabel(product.gender);
    // "Shoes · Men", but only "Men" for the Men category.
    var subtitle = [
      if (category.isNotEmpty) category,
      if (category.toLowerCase() != gender.toLowerCase()) gender,
    ].join(' · ');

    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: busy ? null : onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 4, 12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AdminNetworkImage(
                url: product.images.isEmpty
                  ? ''
                  : ImageDisplayHelper.generateProductImageURL(product.images.first),
                width: 72,
                height: 72,
                dimmed: product.archived,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: palette.textPrimary,
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: palette.textMuted, fontSize: 13),
                    ),
                    if (sku.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        'SKU $sku',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: palette.textMuted, fontSize: 12),
                      ),
                    ],
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 8,
                      runSpacing: 2,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          AdminFormat.currency(discounted ? product.discountedPrice : product.price),
                          style: TextStyle(
                            color: palette.textPrimary,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        if (discounted)
                          Text(
                            AdminFormat.currency(product.price),
                            style: TextStyle(
                              color: palette.textMuted,
                              fontSize: 13,
                              decoration: TextDecoration.lineThrough,
                              decorationColor: palette.textMuted,
                            ),
                          ),
                        Text(
                          '${product.salesNumber} sold',
                          style: TextStyle(color: palette.textMuted, fontSize: 13),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        StockBadge(stock: product.stock),
                        if (product.archived) const ArchivedBadge(),
                      ],
                    ),
                  ],
                ),
              ),
              if (busy)
                const Padding(
                  padding: EdgeInsets.all(14),
                  child: AdminSpinner(size: 20),
                )
              else
                PopupMenuButton<ProductMenuAction>(
                  tooltip: 'Product actions',
                  icon: Icon(Icons.more_vert_rounded, color: palette.icon),
                  onSelected: onAction,
                  itemBuilder: (context) => [
                    const PopupMenuItem(
                      value: ProductMenuAction.edit,
                      child: ListTile(
                        leading: Icon(Icons.edit_outlined),
                        title: Text('Edit'),
                        contentPadding: EdgeInsets.zero,
                      ),
                    ),
                    if (product.archived)
                      const PopupMenuItem(
                        value: ProductMenuAction.restore,
                        child: ListTile(
                          leading: Icon(Icons.unarchive_outlined),
                          title: Text('Restore to store'),
                          contentPadding: EdgeInsets.zero,
                        ),
                      )
                    else
                      const PopupMenuItem(
                        value: ProductMenuAction.archive,
                        child: ListTile(
                          leading: Icon(Icons.archive_outlined),
                          title: Text('Archive (hide from store)'),
                          contentPadding: EdgeInsets.zero,
                        ),
                      ),
                    PopupMenuItem(
                      value: ProductMenuAction.delete,
                      child: ListTile(
                        leading: Icon(Icons.delete_outline_rounded, color: palette.danger),
                        title: Text('Delete', style: TextStyle(color: palette.danger)),
                        contentPadding: EdgeInsets.zero,
                      ),
                    ),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }
}
