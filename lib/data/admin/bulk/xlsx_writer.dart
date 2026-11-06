import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';

/// Cell styles of [XlsxWriter] (indexes into styles.xml cellXfs).
enum XlsxStyle {
  normal,

  /// Bold on an amber fill with a border: a required column header.
  requiredHeader,

  /// Bold on a grey fill with a border: an optional column header, or the
  /// header of a table.
  header,

  /// Text number format ("@"), so Excel keeps codes like "001" or "1-2" as
  /// typed instead of turning them into numbers or dates.
  text,

  /// Wrapped text, aligned to the top.
  wrap,
  bold,
  title,
}

class XlsxCell {
  final String text;
  final XlsxStyle style;

  const XlsxCell(this.text, [this.style = XlsxStyle.normal]);
}

/// A drop-down list on a column range. The list is a suggestion: other
/// values can still be typed.
class XlsxListValidation {
  /// Cell range, e.g. "D2:D501".
  final String range;

  /// Either quoted values ('"Men,Women"') or a range on another sheet
  /// ("Instructions!\$A\$20:\$A\$30").
  final String source;

  const XlsxListValidation(this.range, this.source);
}

class XlsxSheet {
  final String name;
  final List<List<XlsxCell ?>> rows;

  /// Column widths in characters, from column A.
  final List<double> columnWidths;

  /// Default style of every column (for cells the admin fills in later).
  final List<XlsxStyle ?> columnStyles;

  /// Rows kept visible while scrolling.
  final int frozenRows;
  final List<XlsxListValidation> validations;

  const XlsxSheet({
    required this.name,
    required this.rows,
    this.columnWidths = const [],
    this.columnStyles = const [],
    this.frozenRows = 0,
    this.validations = const [],
  });
}

/// Writes a small .xlsx workbook by hand: shared strings, a fixed set of
/// [XlsxStyle]s, column widths and styles, a frozen header and drop-down
/// lists. The first sheet is the one that opens. Only the parts every
/// spreadsheet app needs are written, in the order the schema requires.
class XlsxWriter {

  static Uint8List write(List<XlsxSheet> sheets) {
    var strings = <String>[];
    var stringIndex = <String, int>{};
    var references = 0;
    int share(String text) {
      references++;
      return stringIndex.putIfAbsent(text, () {
        strings.add(text);
        return strings.length - 1;
      });
    }

    var archive = Archive();
    void add(String path, String content) {
      var bytes = utf8.encode(content);
      archive.addFile(ArchiveFile(path, bytes.length, bytes));
    }

    add('[Content_Types].xml', _contentTypes(sheets.length));
    add('_rels/.rels', _rootRels);
    add('xl/workbook.xml', _workbook(sheets));
    add('xl/_rels/workbook.xml.rels', _workbookRels(sheets.length));
    add('xl/styles.xml', _styles);
    for (var i = 0; i < sheets.length; i++) {
      add('xl/worksheets/sheet${i + 1}.xml', _worksheet(sheets[i], selected: i == 0, share: share));
    }
    add('xl/sharedStrings.xml', _sharedStrings(strings, references));

    return Uint8List.fromList(ZipEncoder().encode(archive)!);
  }

  /// "A" for 0, "AB" for 27.
  static String columnName(int index) {
    var name = '';
    var number = index + 1;
    while (number > 0) {
      var remainder = (number - 1) % 26;
      name = String.fromCharCode(0x41 + remainder) + name;
      number = (number - 1) ~/ 26;
    }
    return name;
  }

  static String _escape(String text) {
    var escaped = text
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;')
      .replaceAll('"', '&quot;');
    // Characters XML 1.0 does not allow (other control characters).
    return escaped.replaceAll(RegExp('[\u0000-\u0008\u000B\u000C\u000E-\u001F]'), '');
  }

  static const _header = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n';
  static const _main = 'http://schemas.openxmlformats.org/spreadsheetml/2006/main';
  static const _officeRels = 'http://schemas.openxmlformats.org/officeDocument/2006/relationships';

  static String _contentTypes(int sheetCount) {
    var sheets = [
      for (var i = 1; i <= sheetCount; i++)
        '<Override PartName="/xl/worksheets/sheet$i.xml" '
          'ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>',
    ].join();
    return '$_header<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
      '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
      '<Default Extension="xml" ContentType="application/xml"/>'
      '<Override PartName="/xl/workbook.xml" '
        'ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>'
      '$sheets'
      '<Override PartName="/xl/styles.xml" '
        'ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/>'
      '<Override PartName="/xl/sharedStrings.xml" '
        'ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sharedStrings+xml"/>'
      '</Types>';
  }

  static const _rootRels = '$_header<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
    '<Relationship Id="rId1" Type="$_officeRels/officeDocument" Target="xl/workbook.xml"/>'
    '</Relationships>';

  static String _workbook(List<XlsxSheet> sheets) {
    var entries = [
      for (var i = 0; i < sheets.length; i++)
        '<sheet name="${_escape(sheets[i].name)}" sheetId="${i + 1}" r:id="rId${i + 1}"/>',
    ].join();
    return '$_header<workbook xmlns="$_main" xmlns:r="$_officeRels">'
      '<bookViews><workbookView activeTab="0"/></bookViews>'
      '<sheets>$entries</sheets>'
      '</workbook>';
  }

  static String _workbookRels(int sheetCount) {
    var sheets = [
      for (var i = 1; i <= sheetCount; i++)
        '<Relationship Id="rId$i" Type="$_officeRels/worksheet" Target="worksheets/sheet$i.xml"/>',
    ].join();
    return '$_header<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
      '$sheets'
      '<Relationship Id="rId${sheetCount + 1}" Type="$_officeRels/styles" Target="styles.xml"/>'
      '<Relationship Id="rId${sheetCount + 2}" Type="$_officeRels/sharedStrings" Target="sharedStrings.xml"/>'
      '</Relationships>';
  }

  // Fonts: 0 normal, 1 bold, 2 bold 14 pt. Fills: 0 none, 1 gray125 (both
  // required by the format), 2 amber, 3 grey. Borders: 0 none, 1 thin.
  static const _styles = '$_header<styleSheet xmlns="$_main">'
    '<fonts count="3">'
      '<font><sz val="11"/><name val="Calibri"/><family val="2"/></font>'
      '<font><b/><sz val="11"/><name val="Calibri"/><family val="2"/></font>'
      '<font><b/><sz val="14"/><name val="Calibri"/><family val="2"/></font>'
    '</fonts>'
    '<fills count="4">'
      '<fill><patternFill patternType="none"/></fill>'
      '<fill><patternFill patternType="gray125"/></fill>'
      '<fill><patternFill patternType="solid"><fgColor rgb="FFFDE68A"/><bgColor indexed="64"/></patternFill></fill>'
      '<fill><patternFill patternType="solid"><fgColor rgb="FFE5E7EB"/><bgColor indexed="64"/></patternFill></fill>'
    '</fills>'
    '<borders count="2">'
      '<border><left/><right/><top/><bottom/><diagonal/></border>'
      '<border><left style="thin"><color rgb="FF9CA3AF"/></left><right style="thin"><color rgb="FF9CA3AF"/></right>'
        '<top style="thin"><color rgb="FF9CA3AF"/></top><bottom style="thin"><color rgb="FF9CA3AF"/></bottom>'
        '<diagonal/></border>'
    '</borders>'
    '<cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs>'
    // Same order as XlsxStyle.
    '<cellXfs count="7">'
      '<xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/>'
      '<xf numFmtId="0" fontId="1" fillId="2" borderId="1" xfId="0" applyFont="1" applyFill="1" applyBorder="1" '
        'applyAlignment="1"><alignment vertical="center" wrapText="1"/></xf>'
      '<xf numFmtId="0" fontId="1" fillId="3" borderId="1" xfId="0" applyFont="1" applyFill="1" applyBorder="1" '
        'applyAlignment="1"><alignment vertical="center" wrapText="1"/></xf>'
      '<xf numFmtId="49" fontId="0" fillId="0" borderId="0" xfId="0" applyNumberFormat="1"/>'
      '<xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0" applyAlignment="1">'
        '<alignment vertical="top" wrapText="1"/></xf>'
      '<xf numFmtId="0" fontId="1" fillId="0" borderId="0" xfId="0" applyFont="1"/>'
      '<xf numFmtId="0" fontId="2" fillId="0" borderId="0" xfId="0" applyFont="1"/>'
    '</cellXfs>'
    '<cellStyles count="1"><cellStyle name="Normal" xfId="0" builtinId="0"/></cellStyles>'
    '<dxfs count="0"/>'
    '<tableStyles count="0"/>'
    '</styleSheet>';

  static String _worksheet(XlsxSheet sheet, {required bool selected, required int Function(String) share}) {
    var out = StringBuffer('$_header<worksheet xmlns="$_main" xmlns:r="$_officeRels">');

    var width = sheet.rows.fold<int>(1, (max, row) => row.length > max ? row.length : max);
    var height = sheet.rows.isEmpty ? 1 : sheet.rows.length;
    out.write('<dimension ref="A1:${columnName(width - 1)}$height"/>');

    out.write('<sheetViews><sheetView workbookViewId="0"${selected ? ' tabSelected="1"' : ''}>');
    if (sheet.frozenRows > 0) {
      var topLeft = 'A${sheet.frozenRows + 1}';
      out.write('<pane ySplit="${sheet.frozenRows}" topLeftCell="$topLeft" activePane="bottomLeft" state="frozen"/>'
        '<selection pane="bottomLeft" activeCell="$topLeft" sqref="$topLeft"/>');
    }
    out.write('</sheetView></sheetViews>');
    out.write('<sheetFormatPr defaultRowHeight="15"/>');

    var columns = sheet.columnWidths.length > sheet.columnStyles.length
      ? sheet.columnWidths.length
      : sheet.columnStyles.length;
    if (columns > 0) {
      out.write('<cols>');
      for (var i = 0; i < columns; i++) {
        var columnWidth = i < sheet.columnWidths.length ? sheet.columnWidths[i] : 10.0;
        var style = i < sheet.columnStyles.length ? sheet.columnStyles[i] : null;
        out.write('<col min="${i + 1}" max="${i + 1}" width="$columnWidth" customWidth="1"'
          '${style == null ? '' : ' style="${style.index}"'}/>');
      }
      out.write('</cols>');
    }

    out.write('<sheetData>');
    for (var r = 0; r < sheet.rows.length; r++) {
      var cells = sheet.rows[r];
      if (cells.every((cell) => cell == null)) continue;
      out.write('<row r="${r + 1}">');
      for (var c = 0; c < cells.length; c++) {
        var cell = cells[c];
        if (cell == null) continue;
        var reference = '${columnName(c)}${r + 1}';
        var style = cell.style == XlsxStyle.normal ? '' : ' s="${cell.style.index}"';
        out.write('<c r="$reference"$style t="s"><v>${share(cell.text)}</v></c>');
      }
      out.write('</row>');
    }
    out.write('</sheetData>');

    if (sheet.validations.isNotEmpty) {
      out.write('<dataValidations count="${sheet.validations.length}">');
      for (var validation in sheet.validations) {
        out.write('<dataValidation type="list" allowBlank="1" showInputMessage="1" showErrorMessage="0" '
          'sqref="${validation.range}"><formula1>${_escape(validation.source)}</formula1></dataValidation>');
      }
      out.write('</dataValidations>');
    }

    out.write('<pageMargins left="0.7" right="0.7" top="0.75" bottom="0.75" header="0.3" footer="0.3"/>');
    out.write('</worksheet>');
    return out.toString();
  }

  static String _sharedStrings(List<String> strings, int references) {
    var items = strings.map((text) {
      var preserve = text != text.trim() || text.contains('\n') ? ' xml:space="preserve"' : '';
      return '<si><t$preserve>${_escape(text)}</t></si>';
    }).join();
    return '$_header<sst xmlns="$_main" count="$references" uniqueCount="${strings.length}">$items</sst>';
  }
}
