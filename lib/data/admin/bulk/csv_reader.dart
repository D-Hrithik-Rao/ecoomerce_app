import 'dart:convert';
import 'dart:typed_data';

import 'package:babli_fashion/domain/admin/bulk/product_import.dart';

import 'spreadsheet_table_builder.dart';

/// Reads CSV files (RFC 4180): quoted fields may contain separators, line
/// breaks and doubled quotes; lines may end with CRLF, LF or CR. The
/// separator (comma, semicolon or tab) is detected from the header line,
/// and Excel's "sep=;" first line is honoured.
class CsvReader {

  static const separators = [',', ';', '\t'];

  /// Rows of [bytes] in file order (row number = record number, so it
  /// matches what Excel shows when it opens the file).
  static List<RawSheetRow> read(Uint8List bytes) {
    var text = decode(bytes);
    String separator;
    var hint = _separatorHint.firstMatch(text);
    if (hint != null) {
      separator = hint.group(1)!;
      // The hint line with its line end (CRLF, LF or CR), which Excel does
      // not show as a row.
      text = text.substring(hint.end);
    } else {
      separator = detectSeparator(text);
    }
    var records = parse(text, separator);
    return [
      for (var i = 0; i < records.length; i++)
        RawSheetRow(i + 1, {
          for (var c = 0; c < records[i].length; c++)
            if (records[i][c].trim().isNotEmpty) c: records[i][c],
        }),
    ];
  }

  /// Text of a CSV file: UTF-8 (a BOM is ignored), UTF-16 with a BOM, or
  /// Windows-1252 (Latin-1 plus €, curly quotes, ...) when the bytes are not
  /// valid UTF-8, as older Excel versions save "CSV (Comma delimited)".
  static String decode(Uint8List bytes) {
    if (bytes.length >= 3 && bytes[0] == 0xEF && bytes[1] == 0xBB && bytes[2] == 0xBF) {
      return utf8.decode(bytes.sublist(3), allowMalformed: true);
    }
    if (bytes.length >= 2 && bytes[0] == 0xFF && bytes[1] == 0xFE) return _utf16(bytes, littleEndian: true);
    if (bytes.length >= 2 && bytes[0] == 0xFE && bytes[1] == 0xFF) return _utf16(bytes, littleEndian: false);
    try {
      return utf8.decode(bytes);
    } on FormatException {
      return String.fromCharCodes(bytes.map((byte) => byte >= 0x80 && byte <= 0x9F ? _cp1252[byte - 0x80] : byte));
    }
  }

  /// Splits [text] into records of fields. Lenient like spreadsheet apps: a
  /// quote that does not start a field is kept as text, text after a closing
  /// quote is appended, and an unclosed quote runs to the end of the file.
  static List<List<String>> parse(String text, String separator) {
    const quote = 0x22, cr = 0x0D, lf = 0x0A;
    var sep = separator.codeUnitAt(0);
    var records = <List<String>>[];
    var record = <String>[];
    var field = StringBuffer();
    var inQuotes = false;
    var quoted = false;
    var length = text.length;
    var i = 0;

    void endField() {
      record.add(field.toString());
      field.clear();
      quoted = false;
    }

    while (i < length) {
      var char = text.codeUnitAt(i);
      if (inQuotes) {
        if (char == quote) {
          if (i + 1 < length && text.codeUnitAt(i + 1) == quote) {
            field.writeCharCode(quote);
            i += 2;
            continue;
          }
          inQuotes = false;
        } else {
          field.writeCharCode(char);
        }
        i++;
        continue;
      }
      if (char == quote && !quoted && field.toString().trim().isEmpty) {
        // Opening quote (spaces before it are dropped).
        field.clear();
        inQuotes = true;
        quoted = true;
      } else if (char == sep) {
        endField();
      } else if (char == cr || char == lf) {
        endField();
        records.add(record);
        record = <String>[];
        if (char == cr && i + 1 < length && text.codeUnitAt(i + 1) == lf) i++;
      } else {
        field.writeCharCode(char);
      }
      i++;
    }
    if (field.isNotEmpty || record.isNotEmpty || quoted) {
      endField();
      records.add(record);
    }
    return records;
  }

  /// The candidate that finds a header row with the most known columns in
  /// the first lines; on a tie, the one splitting the first line into the
  /// most fields; on a tie again, comma.
  static String detectSeparator(String text) {
    var sample = text.length > 65536 ? text.substring(0, 65536) : text;
    var best = separators.first;
    var bestScore = -1;
    var bestFields = -1;
    for (var separator in separators) {
      // A line of separators only (",,,") counts: it shows the separator.
      var records = parse(sample, separator)
        .where((record) => record.length > 1 || record.first.trim().isNotEmpty)
        .take(SpreadsheetTableBuilder.headerSearchRows)
        .toList();
      if (records.isEmpty) continue;
      var score = records
        .map((record) => record.where((field) => ProductImportColumns.match(field) != null).length)
        .fold<int>(0, (max, count) => count > max ? count : max);
      var fields = records.first.length;
      if (score > bestScore || (score == bestScore && fields > bestFields)) {
        best = separator;
        bestScore = score;
        bestFields = fields;
      }
    }
    return best;
  }

  /// Excel's optional first line "sep=;", which names the separator.
  static final _separatorHint = RegExp(r'^"?sep=(.)"?[ \t]*(\r\n|\n|\r|$)', caseSensitive: false);

  /// True when [bytes] look like text rather than a binary file (no NUL
  /// bytes and hardly any control characters at the start).
  static bool looksLikeText(Uint8List bytes) {
    if (bytes.length >= 2 && ((bytes[0] == 0xFF && bytes[1] == 0xFE) || (bytes[0] == 0xFE && bytes[1] == 0xFF))) {
      return true;
    }
    var sample = bytes.length > 8192 ? bytes.sublist(0, 8192) : bytes;
    if (sample.isEmpty) return false;
    var control = 0;
    for (var byte in sample) {
      if (byte == 0) return false;
      if (byte < 0x09 || (byte > 0x0D && byte < 0x20)) control++;
    }
    return control * 100 < sample.length;
  }

  static String _utf16(Uint8List bytes, {required bool littleEndian}) {
    var units = <int>[];
    for (var i = 2; i + 1 < bytes.length; i += 2) {
      units.add(littleEndian ? bytes[i] | (bytes[i + 1] << 8) : (bytes[i] << 8) | bytes[i + 1]);
    }
    return String.fromCharCodes(units);
  }

  /// Windows-1252 characters for the bytes 0x80-0x9F (undefined bytes are
  /// kept as their Latin-1 control characters).
  static const _cp1252 = [
    0x20AC, 0x81, 0x201A, 0x0192, 0x201E, 0x2026, 0x2020, 0x2021,
    0x02C6, 0x2030, 0x0160, 0x2039, 0x0152, 0x8D, 0x017D, 0x8F,
    0x90, 0x2018, 0x2019, 0x201C, 0x201D, 0x2022, 0x2013, 0x2014,
    0x02DC, 0x2122, 0x0161, 0x203A, 0x0153, 0x9D, 0x017E, 0x0178,
  ];
}
