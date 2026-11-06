import 'package:babli_fashion/common/helper/images/image_display.dart';
import 'package:babli_fashion/core/configs/theme/theme_extensions.dart';
import 'package:babli_fashion/domain/product/entities/product.dart';
import 'package:flutter/material.dart';

import 'admin_form_theme.dart';
import '../../widgets/admin_network_image.dart';
import 'product_badges.dart';
import 'stock_dialog.dart';

enum InventoryAction {
  decrement,
  increment,
  setStock,
  startTracking,
  stopTracking
}

/// Inventory row with quick -1/+1 buttons, "Set stock" and tracking actions.
class InventoryTile extends StatelessWidget {
  final ProductEntity product;
  final String categoryTitle;
  final bool busy;
  final VoidCallback onOpen;
  final ValueChanged<InventoryAction> onAction;

  const InventoryTile({
    required this.product,
    required this.categoryTitle,
    required this.busy,
    required this.onOpen,
    required this.onAction,
    super.key
  });

  @override
  Widget build(BuildContext context) {
    var palette = context.palette;
    var stock = product.stock;
    var title = product.title.trim().isEmpty ? 'Untitled product' : product.title.trim();
    var sku = product.sku.trim();

    return Card(
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            InkWell(
              onTap: busy ? null : onOpen,
              borderRadius: BorderRadius.circular(8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  AdminNetworkImage(
                    url: product.images.isEmpty
                      ? ''
                      : ImageDisplayHelper.generateProductImageURL(product.images.first),
                    width: 52,
                    height: 52,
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
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          categoryTitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: palette.textMuted, fontSize: 12),
                        ),
                        if (sku.isNotEmpty)
                          Text(
                            'SKU $sku',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(color: palette.textMuted, fontSize: 12),
                          ),
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [
                            StockBadge(stock: stock),
                            if (product.archived) const ArchivedBadge(),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            if (stock == null)
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                runSpacing: 4,
                children: [
                  Text(
                    'Stock is not tracked',
                    style: TextStyle(color: palette.textMuted, fontSize: 13),
                  ),
                  busy
                    ? const Padding(
                        padding: EdgeInsets.all(12),
                        child: AdminSpinner(),
                      )
                    : TextButton.icon(
                        onPressed: () => onAction(InventoryAction.startTracking),
                        icon: const Icon(Icons.add_chart_rounded, size: 18),
                        label: const Text('Track stock'),
                      ),
                ],
              )
            else
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                runSpacing: 4,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton.outlined(
                        tooltip: 'Remove one unit',
                        onPressed: busy || stock <= 0
                          ? null
                          : () => onAction(InventoryAction.decrement),
                        icon: const Icon(Icons.remove_rounded),
                      ),
                      SizedBox(
                        width: 64,
                        child: Center(
                          child: busy
                            ? const AdminSpinner()
                            : Text(
                                '$stock',
                                maxLines: 1,
                                style: TextStyle(
                                  color: palette.textPrimary,
                                  fontSize: 18,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                        ),
                      ),
                      IconButton.outlined(
                        tooltip: 'Add one unit',
                        onPressed: busy || stock >= maxStockValue
                          ? null
                          : () => onAction(InventoryAction.increment),
                        icon: const Icon(Icons.add_rounded),
                      ),
                    ],
                  ),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      TextButton.icon(
                        onPressed: busy ? null : () => onAction(InventoryAction.setStock),
                        icon: const Icon(Icons.edit_outlined, size: 18),
                        label: const Text('Set stock'),
                      ),
                      PopupMenuButton<InventoryAction>(
                        tooltip: 'More stock actions',
                        enabled: !busy,
                        icon: Icon(Icons.more_vert_rounded, color: palette.icon),
                        onSelected: onAction,
                        itemBuilder: (context) => const [
                          PopupMenuItem(
                            value: InventoryAction.stopTracking,
                            child: ListTile(
                              leading: Icon(Icons.block_rounded),
                              title: Text('Stop tracking'),
                              contentPadding: EdgeInsets.zero,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}
