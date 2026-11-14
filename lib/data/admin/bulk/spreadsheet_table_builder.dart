import 'package:babli_fashion/domain/admin/bulk/product_import.dart';

import 'xlsx_writer.dart';

/// A file could not be read. [message] is shown to the admin as is.
class SpreadsheetReadException implements Exception {
  final String message;

  const SpreadsheetReadException(this.message);

  @override
  String toString() => message;
}

/// One row of a sheet as read from the file: the row number Excel shows
/// (1-based) and the text of its non-empty cells by column index (0 = A).
class RawSheetRow {
  final int rowNumber;
  final Map<int, String> cells;

  const RawSheetRow(this.rowNumber, this.cells);
}

/// Turns the rows of a sheet into a [SpreadsheetTable]:
/// - the header row is the first of the first [headerSearchRows] non-empty
///   rows in which at least two cells name a known column
///   ([ProductImportColumns.match]); when there is none, the first
///   non-empty row (the planner then reports the missing columns);
/// - headers and cells are trimmed, line breaks become "\n";
/// - the table reaches the last column with any text, header or data: a
///   column with values but no name gets the header '' (the planner reports
///   it), and empty columns on the right are dropped;
/// - every row below the header gets one text per column and completely
///   empty rows are left out;
/// - the non-empty rows above the header are kept as
///   [SpreadsheetTable.leadingRows] (as wide as their own last text), so the
///   admin can choose another header row.
class SpreadsheetTableBuilder {
  static const headerSearchRows = SpreadsheetTable.headerChoiceRows;

  /// Data rows read at most; larger files are refused before planning.
  static const maxReadRows = ProductImportColumns.maxRows;

  static const tooManyRows = 'The file has more than ${ProductImportColumns.maxRowsLabel} rows. '
    'Split it into files of at most ${ProductImportColumns.maxRowsLabel} rows and upload them one by one.';

  /// Columns read at most (a stray value far to the right would otherwise
  /// make every row that wide).
  static const maxColumns = 1000;

  /// Null when [rows] has no text at all.
  static SpreadsheetTable ? build(String sheetName, Iterable<RawSheetRow> rows) {
    var candidates = <RawSheetRow>[];
    RawSheetRow ? header;
    var leading = <RawSheetRow>[];
    var data = <RawSheetRow>[];

    for (var row in rows) {
      if (!_hasText(row)) continue;
      if (header != null) {
        data.add(row);
        if (data.length > maxReadRows) {
          throw const SpreadsheetReadException(tooManyRows);
        }
        continue;
      }
      candidates.add(row);
      if (_knownColumns(row) >= 2) {
        header = row;
        leading = candidates.sublist(0, candidates.length - 1);
        candidates.clear();
      } else if (candidates.length == headerSearchRows) {
        header = candidates.first;
        data.addAll(candidates.skip(1));
        candidates.clear();
      }
    }
    if (header == null) {
      if (candidates.isEmpty) return null;
      header = candidates.first;
      data.addAll(candidates.skip(1));
    }

    var lastColumn = -1;
    for (var row in [header, ...data]) {
      for (var entry in row.cells.entries) {
        if (entry.key <= lastColumn || clean(entry.value).isEmpty) continue;
        if (entry.key >= maxColumns) {
          throw SpreadsheetReadException('Row ${row.rowNumber} has a value in column '
            '${XlsxWriter.columnName(entry.key)}, too far to the right. Delete it and upload the file again.');
        }
        lastColumn = entry.key;
      }
    }
    var headers = [for (var i = 0; i <= lastColumn; i++) clean(header.cells[i] ?? '')];

    var tableRows = <SpreadsheetRow>[];
    for (var row in data) {
      var cells = [for (var i = 0; i < headers.length; i++) clean(row.cells[i] ?? '')];
      if (cells.every((cell) => cell.isEmpty)) continue;
      tableRows.add(SpreadsheetRow(rowNumber: row.rowNumber, cells: cells));
    }

    var leadingRows = <SpreadsheetRow>[];
    for (var row in leading) {
      var last = -1;
      for (var entry in row.cells.entries) {
        if (entry.key > last && entry.key < maxColumns && clean(entry.value).isNotEmpty) last = entry.key;
      }
      var width = last + 1 > headers.length ? last + 1 : headers.length;
      leadingRows.add(SpreadsheetRow(
        rowNumber: row.rowNumber,
        cells: [for (var i = 0; i < width; i++) clean(row.cells[i] ?? '')],
      ));
    }

    return SpreadsheetTable(
      sheetName: sheetName,
      headerRowNumber: header.rowNumber,
      headers: headers,
      rows: tableRows,
      leadingRows: leadingRows,
    );
  }

  /// Trimmed, with Windows and old Mac line breaks turned into "\n".
  static String clean(String text) => text.replaceAll('\r\n', '\n').replaceAll('\r', '\n').trim();

  static bool _hasText(RawSheetRow row) => row.cells.values.any((cell) => cell.trim().isNotEmpty);

  static int _knownColumns(RawSheetRow row) {
    return row.cells.values.where((cell) => ProductImportColumns.match(cell) != null).length;
  }
}
