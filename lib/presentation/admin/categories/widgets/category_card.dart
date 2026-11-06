import 'package:babli_fashion/common/helper/images/image_display.dart';
import 'package:babli_fashion/core/configs/theme/theme_extensions.dart';
import 'package:babli_fashion/domain/category/entity/category.dart';
import 'package:babli_fashion/presentation/admin/helpers/admin_format.dart';
import 'package:babli_fashion/presentation/admin/products/widgets/admin_form_theme.dart';
import 'package:babli_fashion/presentation/admin/products/widgets/admin_network_image.dart';
import 'package:babli_fashion/presentation/admin/widgets/status_chips.dart';
import 'package:flutter/material.dart';

enum CategoryMenuAction {
  edit,
  delete
}

/// Category row: round image (as shown in the store), title, id and the
/// number of products using it.
class CategoryCard extends StatelessWidget {
  final CategoryEntity category;

  /// Products using the category; null when the count is unknown.
  final int ? productCount;
  final int archivedCount;
  final bool busy;
  final VoidCallback onTap;
  final ValueChanged<CategoryMenuAction> onAction;

  const CategoryCard({
    required this.category,
    required this.productCount,
    required this.archivedCount,
    required this.busy,
    required this.onTap,
    required this.onAction,
    super.key
  });

  @override
  Widget build(BuildContext context) {
    var palette = context.palette;
    var title = category.title.trim().isEmpty ? 'Untitled category' : category.title.trim();
    var count = productCount;

    Widget countPill;
    if (count == null) {
      countPill = StatusPill(label: 'Product count unavailable', color: palette.textMuted);
    } else if (count == 0) {
      countPill = StatusPill(label: 'No products', color: palette.textMuted);
    } else {
      var label = AdminFormat.plural(count, 'product');
      if (archivedCount > 0) label = '$label · $archivedCount archived';
      countPill = StatusPill(label: label, color: palette.info);
    }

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
                url: category.image.trim().isEmpty
                  ? ''
                  : ImageDisplayHelper.generateCategoryImageURL(category.image.trim()),
                width: 60,
                height: 60,
                shape: BoxShape.circle,
                fit: BoxFit.fill,
                placeholderIcon: Icons.category_outlined,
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
                      'ID: ${category.categoryId}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: palette.textMuted, fontSize: 12),
                    ),
                    const SizedBox(height: 8),
                    countPill,
                  ],
                ),
              ),
              if (busy)
                const Padding(
                  padding: EdgeInsets.all(14),
                  child: AdminSpinner(size: 20),
                )
              else
                PopupMenuButton<CategoryMenuAction>(
                  tooltip: 'Category actions',
                  icon: Icon(Icons.more_vert_rounded, color: palette.icon),
                  onSelected: onAction,
                  itemBuilder: (context) => [
                    const PopupMenuItem(
                      value: CategoryMenuAction.edit,
                      child: ListTile(
                        leading: Icon(Icons.edit_outlined),
                        title: Text('Edit'),
                        contentPadding: EdgeInsets.zero,
                      ),
                    ),
                    PopupMenuItem(
                      value: CategoryMenuAction.delete,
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
