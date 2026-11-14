// Writes test/fixtures/import/erp_report.xlsx: a small, made-up ERP item
// export with the column layout of a real client export (sheet "Report",
// a report title merged over row 2, the header in row 3, one row per size
// and color, shared strings for text, MRP as numbers, an ITEM DESCRIPTION of
// a single space when empty, and two columns without a name that hold
// "entry" markers in a few rows). Every value is invented; never put client
// data in the repository.
//
// test/support/erp_samples.dart holds the same cells and
// test/admin/data/erp_export_fixture_test.dart checks that the reader turns
// this file into exactly them, so change both together.
//
// Usage, from the repository root (pure Dart, only package:archive):
//   dart run tool/import_fixtures/gen_erp_fixture.dart [output.xlsx]
import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';

const title = 'ITEM MASTER WEBSITE';

const headers = [
  'SNO.', 'SYSTEM ITEM CODE', 'ITEM CODE', 'BRAND NAME', 'LEVEL1', 'LEVEL2', 'LEVEL3', 'ITEM NAME',
  'ITEM NAME W/O SHADE', 'SHADE NAME', 'PACK NAME', 'MRP', 'ITEM DESCRIPTION', 'CREATION DATE',
];

/// Row number -> SYSTEM ITEM CODE .. CREATION DATE, then columns O and P
/// (the same as ErpSamples.data). '' in ITEM DESCRIPTION is written as " ".
const data = <int, List<String>>{
  4: ['9001', 'ZX0001', 'DEMO BRAND', 'BOYS', 'KURTA SETS', '(NIL)', 'DEMO KURTA 101 BLUE 01', 'DEMO KURTA 101', 'BLUE', '01', '499', '', '01/02/2025', '', ''],
  5: ['9002', 'ZX0002', 'DEMO BRAND', 'BOYS', 'KURTA SETS', '(NIL)', 'DEMO KURTA 101 BLUE 02', 'DEMO KURTA 101', 'BLUE', '02', '549', '', '01/02/2025', '', ''],
  6: ['9003', 'ZX0003', 'DEMO BRAND', 'BOYS', 'KURTA SETS', '(NIL)', 'DEMO KURTA 101 MAROON 01', 'DEMO KURTA 101', 'MAROON', '01', '499', '', '01/02/2025', '', ''],
  7: ['9004', 'ZX0004', 'DEMO BRAND', 'GIRLS', 'FROCKS', '(NIL)', 'DEMO FROCK 22 PEACH 4', 'DEMO FROCK 22', 'PEACH', '4', '650', 'Soft cotton frock', '03/02/2025', '', ''],
  8: ['9005', 'ZX0005', 'DEMO BRAND', 'GIRLS', 'FROCKS', '(NIL)', 'DEMO FROCK 22 PEACH 5', 'DEMO FROCK 22', 'PEACH', '5', '650', 'Soft cotton frock', '03/02/2025', '', ''],
  9: ['9006', 'ZX0006', 'DEMO BRAND', 'GIRLS', 'FROCKS', '(NIL)', 'DEMO FROCK 22 PINK/R BLUE 4', 'DEMO FROCK 22', 'PINK/R BLUE', '4', '650', 'Soft cotton frock', '03/02/2025', '', ''],
  10: ['9007', 'ZX0007', 'DEMO SCHOOL', 'UNIFORM', 'SCHOOL', 'DEMO SCHOOL', 'DEMO TSHIRT HOUSE K.G TO 10TH ORG 36', 'DEMO TSHIRT HOUSE K.G TO 10TH', 'ORANGE', '36', '320', '', '05/02/2025', '', ''],
  11: ['9008', 'ZX0008', 'DEMO SCHOOL', 'UNIFORM', 'SCHOOL', 'DEMO SCHOOL', 'DEMO TSHIRT HOUSE K.G TO 10TH ORG 38', 'DEMO TSHIRT HOUSE K.G TO 10TH', 'ORANGE', '38', '340', '', '05/02/2025', '', ''],
  12: ['9009', 'ZX0009', 'DEMO SCHOOL', 'UNIFORM', 'SCHOOL', 'DEMO SCHOOL', 'DEMO TSHIRT HOUSE K.G TO 10TH GRN 36', 'DEMO TSHIRT HOUSE K.G TO 10TH', 'GREEN PRINT', '36', '320', '', '05/02/2025', '', ''],
  13: ['9010', 'ZX0010', 'DEMO BRAND', 'UNISEX', 'SOCKS', 'NA', 'DEMO SOCKS 3 PACK ASSORTED FREE', 'DEMO SOCKS 3 PACK', 'ASSORTED', 'FREE', '199', '', '07/02/2025', '', 'entry'],
  14: ['9011', 'ZX0011', 'DEMO BRAND', 'MENS', 'T SHIRTS', '(NIL)', 'DEMO TEE 7 NAVY BLUE M', 'DEMO TEE 7', 'NAVY BLUE', 'M', '399', '', '07/02/2025', '', ''],
  15: ['9012', 'ZX0012', 'DEMO BRAND', 'MENS', 'T SHIRTS', '(NIL)', 'DEMO TEE 7 NAVY BLUE L', 'DEMO TEE 7', 'NAVY BLUE', 'L', '399', '', '07/02/2025', 'entry', ''],
  16: ['9013', 'ZX0013', 'DEMO BRAND', 'LADIES', 'NIGHT SUIT', '(NIL)', 'DEMO NIGHT SUIT 5 WINE XL', 'DEMO NIGHT SUIT 5', 'WINE', 'XL', '899', '', '09/02/2025', '', 'entry'],
  17: ['9014', 'ZX0014', 'DEMO BRAND', 'KIDS', 'BABA SUIT', '(NIL)', 'DEMO BABA SUIT 9 CREAM 00', 'DEMO BABA SUIT 9', 'CREAM', '00', '450', '', '09/02/2025', '', 'entry'],
  18: ['9015', 'ZX0015', '(NIL)', '(NIL)', '(NIL)', '(NIL)', 'DEMO TEST ITEM BLACK 42x42', 'DEMO TEST ITEM', 'BLACK', '42x42', '1', '', '11/02/2025', '', ''],
};

const _main = 'http://schemas.openxmlformats.org/spreadsheetml/2006/main';
const _rel = 'http://schemas.openxmlformats.org/officeDocument/2006/relationships';
const _pkgRel = 'http://schemas.openxmlformats.org/package/2006/relationships';
const _header = '<?xml version="1.0" encoding="utf-8" standalone="yes"?>';

String _escape(String text) => text.replaceAll('&', '&amp;').replaceAll('<', '&lt;').replaceAll('>', '&gt;');

String _column(int index) {
  var letters = '';
  for (var number = index + 1; number > 0; number = (number - 1) ~/ 26) {
    letters = String.fromCharCode(0x41 + (number - 1) % 26) + letters;
  }
  return letters;
}

void main(List<String> args) {
  var output = args.isNotEmpty ? args.first : 'test/fixtures/import/erp_report.xlsx';
  var strings = <String>[];
  var index = <String, int>{};
  var references = 0;
  int share(String text) {
    references++;
    return index.putIfAbsent(text, () {
      strings.add(text);
      return strings.length - 1;
    });
  }

  var sheet = StringBuffer('$_header<worksheet xmlns:r="$_rel" xmlns="$_main">'
    '<dimension ref="A2:P18"/><sheetViews><sheetView workbookViewId="0"/></sheetViews>'
    '<sheetFormatPr defaultRowHeight="12.75"/><sheetData>');
  String text(String ref, String value, int style) => '<c r="$ref" s="$style" t="s"><v>${share(value)}</v></c>';

  // Row 2: the report title in every cell of the merged range A2:N2.
  sheet.write('<row r="2" spans="1:14">');
  for (var c = 0; c < headers.length; c++) {
    sheet.write(text('${_column(c)}2', title, 1));
  }
  sheet.write('</row><row r="3" spans="1:14">');
  for (var c = 0; c < headers.length; c++) {
    sheet.write(text('${_column(c)}3', headers[c], 1));
  }
  sheet.write('</row>');

  data.forEach((row, cells) {
    var values = ['${row - 3}', ...cells];
    sheet.write('<row r="$row" spans="1:16">');
    for (var c = 0; c < values.length; c++) {
      var ref = '${_column(c)}$row';
      var value = values[c];
      if (c == 11) {
        sheet.write('<c r="$ref" s="3"><v>$value</v></c>');             // MRP: a number
      } else if (c == 12 && value.isEmpty) {
        sheet.write(text(ref, ' ', 2));                                // empty description: one space
      } else if (c >= 14) {
        if (value.isNotEmpty) sheet.write(text(ref, value, 2));        // O, P: only the markers
      } else {
        sheet.write(text(ref, value, 2));
      }
    }
    sheet.write('</row>');
  });
  sheet.write('</sheetData><mergeCells count="1"><mergeCell ref="A2:N2"/></mergeCells></worksheet>');

  var shared = StringBuffer('$_header<sst xmlns="$_main" count="$references" uniqueCount="${strings.length}">');
  for (var value in strings) {
    var space = value.trim() != value ? ' xml:space="preserve"' : '';
    shared.write('<si><t$space>${_escape(value)}</t></si>');
  }
  shared.write('</sst>');

  var parts = <String, String>{
    '[Content_Types].xml': '$_header<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
      '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
      '<Default Extension="xml" ContentType="application/xml"/>'
      '<Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>'
      '<Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>'
      '<Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/>'
      '<Override PartName="/xl/sharedStrings.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sharedStrings+xml"/>'
      '</Types>',
    '_rels/.rels': '$_header<Relationships xmlns="$_pkgRel">'
      '<Relationship Id="rId1" Type="$_rel/officeDocument" Target="xl/workbook.xml"/></Relationships>',
    'xl/workbook.xml': '$_header<workbook xmlns:r="$_rel" xmlns="$_main"><sheets>'
      '<sheet name="Report" sheetId="1" r:id="rId1"/></sheets></workbook>',
    'xl/_rels/workbook.xml.rels': '$_header<Relationships xmlns="$_pkgRel">'
      '<Relationship Id="rId1" Type="$_rel/worksheet" Target="worksheets/sheet1.xml"/>'
      '<Relationship Id="rId2" Type="$_rel/styles" Target="styles.xml"/>'
      '<Relationship Id="rId3" Type="$_rel/sharedStrings" Target="sharedStrings.xml"/></Relationships>',
    'xl/styles.xml': '$_header<styleSheet xmlns="$_main">'
      '<fonts count="2"><font><sz val="10"/><name val="Arial"/></font><font><b/><sz val="10"/><name val="Arial"/></font></fonts>'
      '<fills count="2"><fill><patternFill patternType="none"/></fill><fill><patternFill patternType="gray125"/></fill></fills>'
      '<borders count="1"><border/></borders>'
      '<cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs>'
      '<cellXfs count="4"><xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/>'
      '<xf numFmtId="0" fontId="1" fillId="0" borderId="0" xfId="0" applyFont="1"/>'
      '<xf numFmtId="49" fontId="0" fillId="0" borderId="0" xfId="0" applyNumberFormat="1"/>'
      '<xf numFmtId="1" fontId="0" fillId="0" borderId="0" xfId="0" applyNumberFormat="1"/></cellXfs>'
      '</styleSheet>',
    'xl/sharedStrings.xml': shared.toString(),
    'xl/worksheets/sheet1.xml': sheet.toString(),
  };

  var archive = Archive();
  parts.forEach((name, content) {
    var bytes = utf8.encode(content);
    archive.addFile(ArchiveFile(name, bytes.length, bytes));
  });
  var zip = ZipEncoder().encode(archive)!;
  File(output).writeAsBytesSync(zip);
  stdout.writeln('Wrote $output (${zip.length} bytes, ${data.length} data rows).');
}
