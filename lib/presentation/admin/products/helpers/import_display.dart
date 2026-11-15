import 'package:babli_fashion/core/configs/theme/theme_extensions.dart';
import 'package:babli_fashion/domain/admin/bulk/product_import.dart';
import 'package:babli_fashion/domain/admin/bulk/product_import_mapping.dart';
import 'package:babli_fashion/domain/admin/entities/product_draft.dart';
import 'package:babli_fashion/domain/category/entity/category.dart';
import 'package:babli_fashion/presentation/admin/helpers/admin_format.dart';
import 'package:flutter/material.dart';

import 'product_filters.dart';

/// Rows shown in the bulk upload preview, chosen with the summary chips.
enum ImportRowFilter {
  all('All'),
  create('New'),
  update('Updates'),
  unchanged('No changes'),
  invalid('Errors'),

  /// Grouped products whose rows had different prices (shown only when
  /// there are any).
  priceVaries('Price varies');

  final String label;
  const ImportRowFilter(this.label);

  bool matches(ProductImportRow row) {
    switch (this) {
      case ImportRowFilter.all:
        return true;
      case ImportRowFilter.create:
        return row.action == ProductImportAction.create;
      case ImportRowFilter.update:
        return row.action == ProductImportAction.update;
      case ImportRowFilter.unchanged:
        return row.action == ProductImportAction.unchanged;
      case ImportRowFilter.invalid:
        return row.action == ProductImportAction.invalid;
      case ImportRowFilter.priceVaries:
        return row.priceVaries;
    }
  }

  int count(ProductImportPlan plan) {
    switch (this) {
      case ImportRowFilter.all:
        return plan.rows.length;
      case ImportRowFilter.create:
        return plan.createCount;
      case ImportRowFilter.update:
        return plan.updateCount;
      case ImportRowFilter.unchanged:
        return plan.unchangedCount;
      case ImportRowFilter.invalid:
        return plan.invalidCount;
      case ImportRowFilter.priceVaries:
        return plan.priceVariesCount;
    }
  }

  /// The filters offered for [plan]: "Price varies" only when it applies.
  static List<ImportRowFilter> offeredFor(ProductImportPlan plan) => [
    for (var filter in values)
      if (filter != priceVaries || plan.priceVariesCount > 0) filter,
  ];
}

/// "Row 12", or "Rows 4, 5, 9" / "Row 4 + 5 more" for a product made from
/// several file rows.
String importRowLabel(ProductImportRow row) {
  var rows = row.sourceRows;
  if (rows.length < 2) return 'Row ${row.rowNumber}';
  if (rows.length <= 3) return 'Rows ${rows.join(', ')}';
  return 'Row ${rows.first} + ${rows.length - 1} more';
}

/// Badge text for what importing a row does.
String importActionLabel(ProductImportAction action) {
  switch (action) {
    case ProductImportAction.create:
      return 'New';
    case ProductImportAction.update:
      return 'Update';
    case ProductImportAction.unchanged:
      return 'No changes';
    case ProductImportAction.invalid:
      return 'Error';
  }
}

Color importActionColor(BuildContext context, ProductImportAction action) {
  var palette = context.palette;
  switch (action) {
    case ProductImportAction.create:
      return palette.success;
    case ProductImportAction.update:
      return palette.info;
    case ProductImportAction.unchanged:
      return palette.textMuted;
    case ProductImportAction.invalid:
      return palette.danger;
  }
}

/// Column name as the template shows it, e.g. "Image URLs".
String importColumnName(ProductImportField field) => ProductImportColumns.of(field).header;

/// "Row 12 · BF-001 · Cotton Crew T-Shirt", with placeholders for a missing
/// SKU or title.
String importRowHeadline(int rowNumber, String sku, String title) {
  var code = sku.trim().isEmpty ? 'No SKU' : sku.trim();
  var name = title.trim().isEmpty ? 'No title' : title.trim();
  return 'Row $rowNumber · $code · $name';
}

/// "2 rows" style counts for the preview and result.
String importRowCount(int count) => AdminFormat.plural(count, 'row');

/// A new row whose title matches a product you already have that has no SKU,
/// so importing it may add that product a second time. The planner's only
/// warning about the Title column is this one.
bool importRowMayDuplicate(ProductImportRow row) {
  return row.action == ProductImportAction.create &&
    row.warnings.any((issue) => issue.field == ProductImportField.title);
}

/// Text for [field] of [draft], e.g. "₹799.00" for the price, used to show
/// what an update changes.
String importFieldValue(ProductImportField field, ProductDraft draft, List<CategoryEntity> categories) {
  switch (field) {
    case ProductImportField.sku:
      return draft.sku.trim().isEmpty ? 'None' : draft.sku.trim();
    case ProductImportField.title:
      return draft.title.trim().isEmpty ? 'None' : draft.title.trim();
    case ProductImportField.category:
      return importCategoryTitle(draft.categoryId, categories);
    case ProductImportField.subcategory:
      return draft.subcategoryId.trim().isEmpty ? 'None' : importCategoryTitle(draft.subcategoryId, categories);
    case ProductImportField.gender:
      return genderLabel(draft.gender);
    case ProductImportField.price:
      return AdminFormat.currency(draft.price);
    case ProductImportField.discountedPrice:
      return draft.discountedPrice > 0 ? AdminFormat.currency(draft.discountedPrice) : 'No discount';
    case ProductImportField.stock:
      return draft.stock == null ? 'Not tracked' : '${draft.stock}';
    case ProductImportField.sizes:
      return draft.sizes.isEmpty ? 'None' : draft.sizes.join(', ');
    case ProductImportField.colors:
      return draft.colors.isEmpty ? 'None' : draft.colors.map((color) => color.title).join(', ');
    case ProductImportField.images:
      return AdminFormat.plural(draft.images.length, 'image');
    case ProductImportField.description:
      var text = draft.description.trim().replaceAll(RegExp(r'\s+'), ' ');
      if (text.isEmpty) return 'None';
      return text.length > 80 ? '${text.substring(0, 80)}…' : text;
    case ProductImportField.hidden:
      return draft.archived ? 'Yes' : 'No';
  }
}

/// Category title for [categoryId], or the id when it is not in [categories].
String importCategoryTitle(String categoryId, List<CategoryEntity> categories) {
  if (categoryId.trim().isEmpty) return 'No category';
  if (ProductImportCategories.isNew(categoryId)) return '${ProductImportCategories.newTitle(categoryId)} (new)';
  if (ProductImportCategories.isNewSub(categoryId)) return '${ProductImportCategories.newSubTitle(categoryId)} (new)';
  for (var category in categories) {
    if (category.categoryId == categoryId) return category.title;
  }
  return categoryId;
}
