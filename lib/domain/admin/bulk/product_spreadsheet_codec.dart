import 'dart:typed_data';

import 'package:dartz/dartz.dart';
import 'package:babli_fashion/domain/category/entity/category.dart';

import 'product_import.dart';

/// Reads import files and builds the template. Every `Left` carries a
/// user-facing message.
abstract class ProductSpreadsheetCodec {

  static const supportedExtensions = ['xlsx', 'csv'];

  /// Files larger than this are refused before reading.
  static const maxFileBytes = 5 * 1024 * 1024;

  /// Neutral: every business's admins download it (no business name is
  /// hard-coded, MULTI_BUSINESS_SPEC.md §1 R10).
  static const templateFileName = 'products-template.xlsx';

  /// Reads the products of [file] (.xlsx or .csv). The content decides the
  /// format, so a CSV file saved with an .xlsx name (or the other way round)
  /// is still read.
  ///
  /// .xlsx: the sheet named "Products" (any case) when there is one,
  /// otherwise the first sheet that has any text. The header row is the
  /// first of the first 20 non-empty rows in which at least two cells name a
  /// known column ([ProductImportColumns.match]); when there is none, the
  /// first non-empty row (the planner then reports the missing columns).
  /// .csv: UTF-8 (a BOM is ignored), UTF-16 with a BOM, or Windows-1252;
  /// comma, semicolon or tab separated (Excel's "sep=" first line is
  /// honoured); quoted fields may contain separators, quotes ("") and line
  /// breaks. The header row is found as for .xlsx.
  Future<Either<String, SpreadsheetTable>> read(SpreadsheetFile file);

  /// An .xlsx template: a "Products" sheet with only the header row (no
  /// sample products, so uploading the template unchanged imports nothing)
  /// and an "Instructions" sheet describing every column, listing
  /// [categories] and the color names that can be used without a hex code.
  Future<Either<String, Uint8List>> buildTemplate(List<CategoryEntity> categories);
}
