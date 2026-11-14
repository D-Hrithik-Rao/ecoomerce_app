import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:babli_fashion/domain/admin/bulk/product_import.dart';
import 'package:xml/xml_events.dart';

import 'spreadsheet_table_builder.dart';

/// A worksheet listed in the workbook.
class XlsxSheetInfo {
  final String name;

  /// Part path inside the zip, e.g. "xl/worksheets/sheet1.xml".
  final String path;
  final bool hidden;

  const XlsxSheetInfo({required this.name, required this.path, required this.hidden});
}

/// Reads the cell texts of an .xlsx file with package:archive and
/// package:xml only. It follows the package relationships instead of fixed
/// paths, matches element names without their namespace prefix and part
/// names without case, and keeps column positions from the cell references
/// (or counts cells that have none), so files saved by Excel, Google
/// Sheets, LibreOffice, Numbers and export tools read the same.
///
/// Cell texts follow [SpreadsheetRow.cells]: whole numbers without ".0",
/// no scientific notation for normal numbers (15 significant digits, as
/// Excel shows them), booleans as TRUE/FALSE, date-formatted numbers as
/// yyyy-mm-dd (with hh:mm for date-times), percent-formatted numbers as
/// Excel shows them (0.5 -> "50%"), formulas as "=" + formula.
class XlsxReader {

  /// Parts larger than this (uncompressed) are refused: an ERP export of
  /// 5,600 rows and 16 columns is about 3.5 MB, so 20,000 rows fit easily.
  static const maxPartBytes = 40 * 1024 * 1024;

  /// All parts read from one file inflate to at most this together.
  static const maxTotalBytes = 2 * maxPartBytes;

  static const tooLarge = 'This file is too large to read. Split it into smaller files (at most '
    '${ProductImportColumns.maxRowsLabel} rows each) and upload them one by one.';

  final _Parts _parts;
  final List<XlsxSheetInfo> sheets;
  final bool _date1904;
  final List<String> _sharedStrings;

  /// Number kind of every cell style (cellXfs index).
  final List<_NumberKind> _styleKinds;

  XlsxReader._(this._parts, this.sheets, this._date1904, this._sharedStrings, this._styleKinds);

  /// Throws when [bytes] are not an .xlsx workbook, and
  /// [SpreadsheetReadException] when a part inflates past the size limits.
  factory XlsxReader(Uint8List bytes) {
    var parts = _Parts(ZipDecoder().decodeBytes(bytes));

    var rootRels = _relationships(parts, '_rels/.rels', '');
    var workbookPath = rootRels.where((rel) => rel.type.endsWith('/officedocument')).map((rel) => rel.target).firstOrNull
      ?? 'xl/workbook.xml';
    if (!parts.contains(workbookPath)) {
      throw const FormatException('The file has no workbook part.');
    }
    var workbookDir = _directory(workbookPath);
    var rels = {
      for (var rel in _relationships(parts, '${workbookDir}_rels/${_fileName(workbookPath)}.rels', workbookDir))
        rel.id: rel,
    };

    var sheets = <XlsxSheetInfo>[];
    var date1904 = false;
    for (var event in parts.events(workbookPath)) {
      if (event is! XmlStartElementEvent) continue;
      if (event.localName == 'workbookPr') {
        var value = _attribute(event, 'date1904');
        date1904 = value == '1' || value == 'true';
      } else if (event.localName == 'sheet') {
        var rel = rels[_attribute(event, 'id')];
        if (rel == null || !rel.type.endsWith('/worksheet')) continue;
        var state = _attribute(event, 'state') ?? 'visible';
        sheets.add(XlsxSheetInfo(name: _attribute(event, 'name') ?? '', path: rel.target, hidden: state != 'visible'));
      }
    }

    String ? relTarget(String type) => rels.values.where((rel) => rel.type.endsWith(type)).map((rel) => rel.target).firstOrNull;
    var sharedStringsPath = relTarget('/sharedstrings');
    var stylesPath = relTarget('/styles');
    return XlsxReader._(
      parts,
      sheets,
      date1904,
      sharedStringsPath == null ? const [] : _readSharedStrings(parts, sharedStringsPath),
      stylesPath == null ? const [] : _readStyleKinds(parts, stylesPath),
    );
  }

  /// Inflates every part of the zip in [bytes] and throws
  /// [SpreadsheetReadException] when one, or all of them together, grow past
  /// the size limits. For readers that inflate every part in full, without a
  /// limit (the `excel` package).
  static void checkSizes(Uint8List bytes) {
    var parts = _Parts(ZipDecoder().decodeBytes(bytes));
    for (var file in parts.files) {
      parts.inflate(file);
    }
  }

  /// True for a number format that shows numbers as percentages ("0%",
  /// "0.00%"): Excel stores 50% as 0.5.
  static bool isPercentFormat(String code) => _kindOfCode(code) == _NumberKind.percent;

  /// The rows of [sheet] that have at least one non-empty cell.
  Iterable<RawSheetRow> rows(XlsxSheetInfo sheet) sync* {
    if (!_parts.contains(sheet.path)) return;
    var sharedFormulas = <String, String>{};
    var rowNumber = 0;
    Map<int, String> ? cells;
    var nextColumn = 0;

    // The cell being read.
    var inCell = false;
    var column = 0;
    String ? type;
    var style = 0;
    var value = StringBuffer();
    var formula = StringBuffer();
    var inline = StringBuffer();
    var hasFormula = false;
    String ? sharedIndex;
    StringBuffer ? target;
    var inInline = false;
    var phonetic = 0;

    for (var event in _parts.events(sheet.path)) {
      if (event is XmlStartElementEvent) {
        switch (event.localName) {
          case 'row':
            rowNumber = int.tryParse(_attribute(event, 'r') ?? '') ?? rowNumber + 1;
            nextColumn = 0;
            cells = event.isSelfClosing ? null : <int, String>{};
          case 'c':
            if (cells == null) continue;
            column = _columnIndex(_attribute(event, 'r')) ?? nextColumn;
            nextColumn = column + 1;
            type = _attribute(event, 't');
            style = int.tryParse(_attribute(event, 's') ?? '') ?? 0;
            value.clear();
            formula.clear();
            inline.clear();
            hasFormula = false;
            sharedIndex = null;
            inInline = false;
            phonetic = 0;
            inCell = !event.isSelfClosing;
          case 'v':
            if (inCell && !event.isSelfClosing) target = value;
          case 'f':
            if (!inCell) continue;
            hasFormula = true;
            sharedIndex = _attribute(event, 't') == 'shared' ? _attribute(event, 'si') : null;
            if (!event.isSelfClosing) target = formula;
          case 'is':
            if (inCell && !event.isSelfClosing) inInline = true;
          case 'rPh':
            if (inInline && !event.isSelfClosing) phonetic++;
          case 't':
            if (inInline && phonetic == 0 && !event.isSelfClosing) target = inline;
        }
      } else if (event is XmlEndElementEvent) {
        switch (event.localName) {
          case 'v':
          case 'f':
          case 't':
            target = null;
          case 'rPh':
            if (phonetic > 0) phonetic--;
          case 'is':
            inInline = false;
          case 'c':
            if (!inCell) continue;
            inCell = false;
            target = null;
            if (hasFormula && sharedIndex != null) {
              if (formula.isNotEmpty) {
                sharedFormulas[sharedIndex] = formula.toString();
              } else {
                formula.write(sharedFormulas[sharedIndex] ?? '');
              }
            }
            var text = hasFormula
              ? '=${formula.toString().trim()}'
              : _cellText(type, value.toString(), inline.toString(), style);
            if (text.trim().isNotEmpty) cells?[column] = text;
          case 'row':
            var row = cells;
            cells = null;
            if (row != null && row.isNotEmpty) yield RawSheetRow(rowNumber, row);
          case 'sheetData':
            return;
        }
      } else if (event is XmlTextEvent) {
        target?.write(event.value);
      } else if (event is XmlCDATAEvent) {
        target?.write(event.value);
      }
    }
  }

  String _cellText(String ? type, String value, String inline, int style) {
    switch (type) {
      case 's':
        var index = int.tryParse(value.trim());
        return index == null || index < 0 || index >= _sharedStrings.length ? '' : _sharedStrings[index];
      case 'inlineStr':
        return _unescape(inline);
      case 'str':
        return _unescape(value);
      case 'b':
        var flag = value.trim().toLowerCase();
        return flag == '1' || flag == 'true' ? 'TRUE' : 'FALSE';
      case 'e':
        return value.trim();
      case 'd':
        return _isoDateText(value.trim());
      default:
        var number = double.tryParse(value.trim());
        if (number == null) return value.trim();
        var kind = style >= 0 && style < _styleKinds.length ? _styleKinds[style] : _NumberKind.number;
        return switch (kind) {
          _NumberKind.number => XlsxNumbers.plain(number),
          // As Excel shows it ("50%"), so a percentage is never read as an amount.
          _NumberKind.percent => XlsxNumbers.percent(number),
          _ => _serialText(number, kind),
        };
    }
  }

  String _serialText(double serial, _NumberKind kind) {
    var epoch = _date1904 ? DateTime.utc(1904, 1, 1) : DateTime.utc(1899, 12, 30);
    var moment = epoch.add(Duration(milliseconds: (serial * Duration.millisecondsPerDay).round()));
    switch (kind) {
      case _NumberKind.date:
        return XlsxNumbers.date(moment);
      case _NumberKind.time:
        return XlsxNumbers.time(moment);
      case _NumberKind.dateTime:
        return '${XlsxNumbers.date(moment)} ${XlsxNumbers.time(moment)}';
      case _NumberKind.number:
      case _NumberKind.percent:
        return XlsxNumbers.plain(serial);
    }
  }

  static String _isoDateText(String value) {
    var moment = DateTime.tryParse(value);
    if (moment == null) return value;
    var midnight = moment.hour == 0 && moment.minute == 0 && moment.second == 0;
    return midnight ? XlsxNumbers.date(moment) : '${XlsxNumbers.date(moment)} ${XlsxNumbers.time(moment)}';
  }

  // ---------------------------------------------------------------- Parts

  static List<String> _readSharedStrings(_Parts parts, String path) {
    var strings = <String>[];
    if (!parts.contains(path)) return strings;
    var text = StringBuffer();
    var inItem = false;
    var inText = false;
    var phonetic = 0;
    for (var event in parts.events(path)) {
      if (event is XmlStartElementEvent) {
        switch (event.localName) {
          case 'si':
            if (event.isSelfClosing) {
              strings.add('');
            } else {
              inItem = true;
              text.clear();
            }
          case 'rPh':
            if (!event.isSelfClosing) phonetic++;
          case 't':
            if (inItem && phonetic == 0 && !event.isSelfClosing) inText = true;
        }
      } else if (event is XmlEndElementEvent) {
        switch (event.localName) {
          case 't':
            inText = false;
          case 'rPh':
            if (phonetic > 0) phonetic--;
          case 'si':
            inItem = false;
            strings.add(_unescape(text.toString()));
        }
      } else if (inText && event is XmlTextEvent) {
        text.write(event.value);
      } else if (inText && event is XmlCDATAEvent) {
        text.write(event.value);
      }
    }
    return strings;
  }

  static List<_NumberKind> _readStyleKinds(_Parts parts, String path) {
    if (!parts.contains(path)) return const [];
    var formats = <int, String>{};
    var formatIds = <int>[];
    var inCellXfs = false;
    for (var event in parts.events(path)) {
      if (event is XmlStartElementEvent) {
        switch (event.localName) {
          case 'numFmt':
            var id = int.tryParse(_attribute(event, 'numFmtId') ?? '');
            if (id != null) formats[id] = _attribute(event, 'formatCode') ?? '';
          case 'cellXfs':
            inCellXfs = !event.isSelfClosing;
          case 'xf':
            if (inCellXfs) formatIds.add(int.tryParse(_attribute(event, 'numFmtId') ?? '') ?? 0);
        }
      } else if (event is XmlEndElementEvent && event.localName == 'cellXfs') {
        inCellXfs = false;
      }
    }
    return [for (var id in formatIds) _kindOf(id, formats[id])];
  }

  static List<_Relationship> _relationships(_Parts parts, String path, String baseDir) {
    var rels = <_Relationship>[];
    if (!parts.contains(path)) return rels;
    for (var event in parts.events(path)) {
      if (event is! XmlStartElementEvent || event.localName != 'Relationship') continue;
      if ((_attribute(event, 'TargetMode') ?? '').toLowerCase() == 'external') continue;
      var target = _attribute(event, 'Target');
      if (target == null) continue;
      rels.add(_Relationship(
        _attribute(event, 'Id') ?? '',
        (_attribute(event, 'Type') ?? '').toLowerCase(),
        _resolve(baseDir, target),
      ));
    }
    return rels;
  }

  static String _decodeXml(Uint8List bytes) {
    if (bytes.length >= 2 && bytes[0] == 0xFF && bytes[1] == 0xFE) {
      return String.fromCharCodes(Uint16List.sublistView(Uint8List.fromList(bytes.sublist(2, bytes.length & ~1))));
    }
    var start = bytes.length >= 3 && bytes[0] == 0xEF && bytes[1] == 0xBB && bytes[2] == 0xBF ? 3 : 0;
    return utf8.decode(bytes.sublist(start), allowMalformed: true);
  }

  // -------------------------------------------------------------- Helpers

  /// Attribute by local name (any namespace prefix, e.g. r:id).
  static String ? _attribute(XmlStartElementEvent event, String localName) {
    for (var attribute in event.attributes) {
      if (attribute.localName == localName) return attribute.value;
    }
    return null;
  }

  /// "B12" -> 1. Null when [reference] has no column letters.
  static int ? _columnIndex(String ? reference) {
    if (reference == null) return null;
    var index = 0;
    var letters = 0;
    for (var unit in reference.toUpperCase().codeUnits) {
      if (unit < 0x41 || unit > 0x5A) break;
      index = index * 26 + (unit - 0x40);
      letters++;
    }
    return letters == 0 || letters > 3 ? null : index - 1;
  }

  /// Target of a relationship as a lower-case part path.
  static String _resolve(String baseDir, String target) {
    var path = target.replaceAll('\\', '/');
    try {
      path = Uri.decodeFull(path);
    } catch (_) {
      // Keep the target as written.
    }
    var segments = <String>[];
    var full = path.startsWith('/') ? path.substring(1) : '$baseDir$path';
    for (var segment in full.split('/')) {
      if (segment.isEmpty || segment == '.') continue;
      if (segment == '..') {
        if (segments.isNotEmpty) segments.removeLast();
      } else {
        segments.add(segment);
      }
    }
    return segments.join('/').toLowerCase();
  }

  static String _directory(String path) {
    var slash = path.lastIndexOf('/');
    return slash < 0 ? '' : path.substring(0, slash + 1);
  }

  static String _fileName(String path) => path.substring(path.lastIndexOf('/') + 1);

  static final _escape = RegExp(r'_x([0-9A-Fa-f]{4})_');

  /// Decodes Excel's "_xHHHH_" escapes (e.g. "_x000D_" for a carriage return).
  static String _unescape(String text) {
    if (!text.contains('_x')) return text;
    return text.replaceAllMapped(_escape, (match) => String.fromCharCode(int.parse(match.group(1)!, radix: 16)));
  }

  // ------------------------------------------------------- Number formats

  static _NumberKind _kindOf(int id, String ? code) {
    if (code != null && code.isNotEmpty) return _kindOfCode(code);
    if (id == 9 || id == 10) return _NumberKind.percent;
    if (id >= 14 && id <= 17) return _NumberKind.date;
    if ((id >= 18 && id <= 21) || (id >= 45 && id <= 47)) return _NumberKind.time;
    if (id == 22) return _NumberKind.dateTime;
    if ((id >= 27 && id <= 36) || (id >= 50 && id <= 58)) return _NumberKind.date;
    return _NumberKind.number;
  }

  /// Looks at the first section of a format code without quoted text,
  /// escaped characters, padding and [colour]/[$-locale] brackets ([h], [m]
  /// and [s] count as time). A % left after that makes a percent format.
  static _NumberKind _kindOfCode(String code) {
    var letters = StringBuffer();
    var i = 0;
    while (i < code.length) {
      var char = code[i];
      if (char == ';') break;
      if (char == '"') {
        var end = code.indexOf('"', i + 1);
        i = end < 0 ? code.length : end + 1;
        continue;
      }
      if (char == '\\' || char == '_' || char == '*') {
        i += 2;
        continue;
      }
      if (char == '[') {
        var end = code.indexOf(']', i + 1);
        var inner = end < 0 ? '' : code.substring(i + 1, end).toLowerCase();
        if (RegExp(r'^(h+|m+|s+)$').hasMatch(inner)) letters.write(inner[0]);
        i = end < 0 ? code.length : end + 1;
        continue;
      }
      letters.write(char.toLowerCase());
      i++;
    }
    var text = letters.toString().replaceAll('general', '').replaceAll('am/pm', 'h').replaceAll('a/p', 'h');
    var hasDate = text.contains('y') || text.contains('d');
    var hasTime = text.contains('h') || text.contains('s');
    if (hasDate && hasTime) return _NumberKind.dateTime;
    if (hasDate) return _NumberKind.date;
    if (hasTime) return _NumberKind.time;
    if (text.contains('%')) return _NumberKind.percent;
    return text.contains('m') ? _NumberKind.date : _NumberKind.number;
  }
}

enum _NumberKind { number, percent, date, time, dateTime }

/// The files of an .xlsx zip by lower-case path. Parts are inflated with a
/// limit, because the sizes in the zip headers are written by whoever made
/// the file, and deflate shrinks repeated text about 1000 times: a 5 MB file
/// could otherwise inflate to gigabytes.
class _Parts {
  final Map<String, ArchiveFile> _files;

  /// Bytes inflated so far, all parts together.
  var _inflated = 0;

  _Parts(Archive archive) : _files = {
    for (var file in archive.files)
      if (file.isFile) file.name.replaceAll('\\', '/').toLowerCase(): file,
  };

  Iterable<ArchiveFile> get files => _files.values;

  bool contains(String path) => _files.containsKey(path.toLowerCase());

  /// XML events of the part at [path]; none when there is no such part.
  Iterable<XmlEvent> events(String path) {
    var file = _files[path.toLowerCase()];
    if (file == null) return const [];
    return parseEvents(XlsxReader._decodeXml(inflate(file)));
  }

  /// Content of [file]. Throws [SpreadsheetReadException] as soon as it grows
  /// past [XlsxReader.maxPartBytes], or all parts past
  /// [XlsxReader.maxTotalBytes].
  Uint8List inflate(ArchiveFile file) {
    var limit = min(XlsxReader.maxPartBytes, XlsxReader.maxTotalBytes - _inflated);
    // Honest headers are refused before inflating anything.
    if (file.size > limit) throw const SpreadsheetReadException(XlsxReader.tooLarge);
    var raw = file.rawContent;
    Uint8List bytes;
    if (raw == null) {
      bytes = Uint8List(0);
    } else if (file.compressionType == ArchiveFile.DEFLATE) {
      var output = _LimitedOutput(limit);
      Inflate.stream(InputStream(raw.toUint8List()), output);
      bytes = output.getBytes() as Uint8List;
    } else if (file.compressionType == ArchiveFile.STORE) {
      bytes = raw.toUint8List();
      if (bytes.length > limit) throw const SpreadsheetReadException(XlsxReader.tooLarge);
    } else {
      throw FormatException('Unsupported compression method ${file.compressionType} for ${file.name}.');
    }
    _inflated += bytes.length;
    return bytes;
  }
}

/// Inflate output that refuses to grow past [limit] bytes.
class _LimitedOutput extends OutputStream {
  final int limit;

  _LimitedOutput(this.limit);

  void _reserve(int count) {
    if (length + count > limit) throw const SpreadsheetReadException(XlsxReader.tooLarge);
  }

  @override
  void writeByte(int value) {
    _reserve(1);
    super.writeByte(value);
  }

  @override
  void writeBytes(List<int> bytes, [int ? len]) {
    _reserve(len ?? bytes.length);
    super.writeBytes(bytes, len);
  }

  @override
  void writeInputStream(InputStreamBase stream) {
    _reserve(stream.length);
    super.writeInputStream(stream);
  }
}

class _Relationship {
  final String id;
  final String type;
  final String target;

  const _Relationship(this.id, this.type, this.target);
}

/// Text forms of numbers and dates shared by the spreadsheet readers.
class XlsxNumbers {

  /// 799.0 -> "799", 1299.5 -> "1299.5", 1.2e-7 -> "0.00000012";
  /// rounded to 15 significant digits like Excel shows numbers, so
  /// 1039.6000000000001 -> "1039.6".
  static String plain(num value) {
    if (!value.isFinite) return value.toString();
    var number = value.toDouble();
    if (number == 0) return '0';
    number = double.parse(number.toStringAsPrecision(15));
    if (number == number.truncateToDouble() && number.abs() < 1e21) {
      return BigInt.from(number).toString();
    }
    var text = number.toString();
    if (!text.contains('e')) return text;
    if (number.abs() >= 1e21) return text;
    // Small numbers: Dart switches to exponent notation below 1e-6.
    var fixed = number.toStringAsFixed(20).replaceFirst(RegExp(r'0+$'), '');
    return fixed.endsWith('.') ? fixed.substring(0, fixed.length - 1) : fixed;
  }

  /// A percent-formatted number as Excel shows it: 0.5 -> "50%".
  static String percent(num value) => '${plain(value * 100)}%';

  static String date(DateTime moment) =>
    '${moment.year.toString().padLeft(4, '0')}-${_two(moment.month)}-${_two(moment.day)}';

  /// hh:mm, or hh:mm:ss when there are seconds.
  static String time(DateTime moment) {
    var text = '${_two(moment.hour)}:${_two(moment.minute)}';
    return moment.second == 0 ? text : '$text:${_two(moment.second)}';
  }

  static String _two(int value) => value.toString().padLeft(2, '0');
}
