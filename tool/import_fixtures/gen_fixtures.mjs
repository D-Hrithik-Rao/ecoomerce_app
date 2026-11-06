// Writes the bulk upload test fixtures in test/fixtures/import with
// spreadsheet writers other than the app's own code: ExcelJS (like Excel
// files), SheetJS (like Google Sheets / other exports, plus a semicolon CSV)
// and hand-built XML (prefixed namespaces, absolute part paths, a workbook
// without styles). test/admin/data/excel_product_spreadsheet_codec_test.dart
// expects exactly these contents, so update it when a fixture changes.
//
// Usage, from this folder:
//   npm install
//   npm run fixtures             (writes to ../../test/fixtures/import)
//   node gen_fixtures.mjs <dir>  (writes somewhere else)
//
// FIXTURE_MODULES_DIR may point to another folder whose node_modules has
// exceljs, xlsx and jszip.
import { createRequire } from 'node:module';
import { mkdirSync, writeFileSync } from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const here = path.dirname(fileURLToPath(import.meta.url));
const modulesDir = path.resolve(process.env.FIXTURE_MODULES_DIR || here);
const outDir = path.resolve(process.argv[2] || path.join(here, '..', '..', 'test', 'fixtures', 'import'));
const require = createRequire(path.join(modulesDir, 'package.json'));
const ExcelJS = require('exceljs');
const XLSX = require('xlsx');
const JSZip = require('jszip');
mkdirSync(outDir, { recursive: true });

const out = (name) => path.join(outDir, name);


// ---------------------------------------------------------------- ExcelJS
async function exceljsFixture() {
  const wb = new ExcelJS.Workbook();
  wb.creator = 'fixture';
  wb.created = new Date(Date.UTC(2026, 9, 1));
  wb.modified = new Date(Date.UTC(2026, 9, 1));
  const readme = wb.addWorksheet('Read me');
  readme.getCell('A1').value = 'Fill in the products sheet.';

  const ws = wb.addWorksheet('products');
  ws.mergeCells('A1:D1');
  ws.getCell('A1').value = 'Babli Fashions - October list';
  ws.getCell('A1').font = { bold: true, size: 14 };
  ws.getRow(3).values = ['SKU *', 'Title *', 'Category *', 'Gender *', 'Price (Rs) *', 'Discounted price', 'Stock',
    'Sizes *', 'Colors *', 'Image URLs *', 'Description', 'Hidden', 'Added on', 'Barcode'];
  ws.getRow(3).font = { bold: true };
  ws.getRow(3).fill = { type: 'pattern', pattern: 'solid', fgColor: { argb: 'FFFDE68A' } };

  ws.getCell('A4').value = 'bf-tee-001';
  ws.getCell('B4').value = { richText: [{ font: { bold: true }, text: 'Cotton ' }, { text: 'Crew T-Shirt' }] };
  ws.getCell('C4').value = 'T-Shirts';
  ws.getCell('D4').value = 'Men';
  ws.getCell('E4').value = 799; ws.getCell('E4').numFmt = '#,##0.00';
  ws.getCell('F4').value = 599;
  ws.getCell('G4').value = 25;
  ws.getCell('H4').value = 'S, M, L';
  ws.getCell('I4').value = 'Black, Mint #98FF98';
  ws.getCell('J4').value = 'https://example.com/tee-front.jpg\nhttps://example.com/tee-back.jpg';
  ws.getCell('J4').alignment = { wrapText: true };
  ws.getCell('K4').value = 'Soft cotton';
  ws.getCell('L4').value = true;
  ws.getCell('M4').value = new Date(Date.UTC(2026, 9, 1)); ws.getCell('M4').numFmt = 'dd-mm-yyyy';
  ws.getCell('N4').value = 8901234567890;

  ws.getCell('A6').value = 'BF-POLO-002';
  ws.getCell('B6').value = 'Polo Shirt';
  ws.getCell('C6').value = 'Shirts';
  ws.getCell('D6').value = 'Women';
  ws.getCell('E6').value = 1299.5; ws.getCell('E6').numFmt = '[Red]#,##0.00';
  ws.getCell('F6').value = { formula: 'E6*0.8', result: 1039.6 };
  ws.getCell('G6').value = 0;
  ws.getCell('H6').value = 'M';
  ws.getCell('I6').value = '#FF0000';
  ws.getCell('J6').value = 'https://example.com/polo.jpg';
  ws.getCell('L6').value = false;
  ws.getCell('M6').value = new Date(Date.UTC(2026, 9, 1, 10, 30)); ws.getCell('M6').numFmt = 'yyyy-mm-dd hh:mm';
  ws.getCell('N6').value = 0.000123;

  ws.getCell('A7').value = 'BF-JEANS-003';
  ws.getCell('B7').value = '  Slim Jeans  ';
  ws.getCell('C7').value = 'Jeans';
  ws.getCell('D7').value = 'Men';
  ws.getCell('E7').value = 2499;
  ws.getCell('E7').numFmt = '_("₹"* #,##0.00_);_("₹"* (#,##0.00);_("₹"* "-"??_);_(@_)';
  ws.getCell('F7').value = '₹1,999';
  ws.getCell('G7').value = 12;
  ws.getCell('H7').value = 30;
  ws.getCell('I7').value = 'Navy';
  ws.getCell('J7').value = 'https://example.com/jeans.jpg';
  ws.getCell('K7').value = 'Stretch denim, mid rise.';
  ws.getCell('L7').value = 'No';
  ws.getColumn(10).width = 50;

  await wb.xlsx.writeFile(out('exceljs_products.xlsx'));
}

// ---------------------------------------------------------------- SheetJS
function sheetjsFixture() {
  const rows = [
    ['SKU', 'Title', 'Category', 'Gender', 'Price', 'Discounted price', 'Stock', 'Sizes', 'Colors', 'Image URLs', 'Description', 'Hidden'],
    ['BF-S-001', 'Linen Shirt', 'Shirts', 'M', 1499, 0, 10, 'M, L', 'White', 'https://example.com/linen.jpg', 'Breathable "linen" & cotton <blend>', 'no'],
    [],
    ['BF-S-002', 'Kurta', 'Shirts', 'F', 999.99, null, null, 'S;M;L', 'Maroon, Gold', 'https://example.com/kurta.jpg', 'Festive', true],
  ];
  const ws = XLSX.utils.aoa_to_sheet(rows);
  ws.F4 = { t: 'n', f: 'E4*0.9', v: 899.991 };
  const wb = XLSX.utils.book_new();
  XLSX.utils.book_append_sheet(wb, ws, 'Products');
  XLSX.utils.book_append_sheet(wb, XLSX.utils.aoa_to_sheet([['Instructions'], ['Use one row per product']]), 'Instructions');
  XLSX.writeFile(wb, out('sheetjs_products.xlsx'), { bookSST: false, compression: true });

  // The same sheet as CSV with semicolons, a BOM, CRLF and a multi-line cell.
  const csvRows = [
    ['SKU', 'Title', 'Category', 'Gender', 'Price', 'Sizes', 'Colors', 'Image URLs', 'Description'],
    ['BF-C-001', 'Cotton; Linen Shirt', 'Shirts', 'Men', '1.499', 'M, L', 'White', 'https://example.com/a.jpg', 'Line one\nLine "two"'],
    ['BF-C-002', 'Kurta', 'Shirts', 'Women', '999', 'S', 'Maroon', 'https://example.com/b.jpg', ''],
  ];
  const csv = XLSX.utils.sheet_to_csv(XLSX.utils.aoa_to_sheet(csvRows), { FS: ';', RS: '\r\n' });
  writeFileSync(out('semicolon_bom.csv'), Buffer.concat([Buffer.from([0xEF, 0xBB, 0xBF]), Buffer.from(csv + '\r\n', 'utf8')]));
}

// ------------------------------------------------------------ Hand-made
const MAIN = 'http://schemas.openxmlformats.org/spreadsheetml/2006/main';
const REL = 'http://schemas.openxmlformats.org/officeDocument/2006/relationships';
const PKG = 'http://schemas.openxmlformats.org/package/2006/relationships';

function serial(y, m, d) {
  return (Date.UTC(y, m - 1, d) - Date.UTC(1899, 11, 30)) / 86400000;
}

async function handmadeFixture() {
  const zip = new JSZip();
  zip.file('[Content_Types].xml', `<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">
<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>
<Default Extension="xml" ContentType="application/xml"/>
<Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>
<Override PartName="/xl/worksheets/info.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>
<Override PartName="/xl/worksheets/data.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>
<Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/>
<Override PartName="/xl/sharedStrings.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sharedStrings+xml"/>
</Types>`);
  zip.file('_rels/.rels', `<?xml version="1.0" encoding="UTF-8"?>
<Relationships xmlns="${PKG}"><Relationship Id="rId1" Type="${REL}/officeDocument" Target="/xl/workbook.xml"/></Relationships>`);
  zip.file('xl/workbook.xml', `<?xml version="1.0" encoding="UTF-8"?>
<x:workbook xmlns:x="${MAIN}" xmlns:r="${REL}">
  <x:workbookPr date1904="false"/>
  <x:sheets>
    <x:sheet name="Info" sheetId="1" state="hidden" r:id="R1"/>
    <x:sheet name="PRODUCTS" sheetId="2" r:id="R2"/>
  </x:sheets>
</x:workbook>`);
  zip.file('xl/_rels/workbook.xml.rels', `<?xml version="1.0" encoding="UTF-8"?>
<Relationships xmlns="${PKG}">
  <Relationship Id="R1" Type="${REL}/worksheet" Target="/xl/worksheets/info.xml"/>
  <Relationship Id="R2" Type="${REL}/worksheet" Target="/xl/worksheets/data.xml"/>
  <Relationship Id="R3" Type="${REL}/sharedStrings" Target="/xl/sharedStrings.xml"/>
  <Relationship Id="R4" Type="${REL}/styles" Target="/xl/styles.xml"/>
</Relationships>`);
  zip.file('xl/styles.xml', `<?xml version="1.0" encoding="UTF-8"?>
<x:styleSheet xmlns:x="${MAIN}">
  <x:numFmts count="2">
    <x:numFmt numFmtId="44" formatCode="_(&quot;₹&quot;* #,##0.00_);_(&quot;₹&quot;* \\(#,##0.00\\);_(&quot;₹&quot;* &quot;-&quot;??_);_(@_)"/>
    <x:numFmt numFmtId="165" formatCode="[Red]0.00"/>
  </x:numFmts>
  <x:fonts count="1"><x:font><x:sz val="11"/><x:name val="Calibri"/></x:font></x:fonts>
  <x:fills count="2"><x:fill><x:patternFill patternType="none"/></x:fill><x:fill><x:patternFill patternType="gray125"/></x:fill></x:fills>
  <x:borders count="1"><x:border><x:left/><x:right/><x:top/><x:bottom/><x:diagonal/></x:border></x:borders>
  <x:cellStyleXfs count="1"><x:xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></x:cellStyleXfs>
  <x:cellXfs count="4">
    <x:xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/>
    <x:xf numFmtId="44" fontId="0" fillId="0" borderId="0" xfId="0" applyNumberFormat="1"/>
    <x:xf numFmtId="14" fontId="0" fillId="0" borderId="0" xfId="0" applyNumberFormat="1"/>
    <x:xf numFmtId="165" fontId="0" fillId="0" borderId="0" xfId="0" applyNumberFormat="1"/>
  </x:cellXfs>
</x:styleSheet>`);
  zip.file('xl/sharedStrings.xml', `<?xml version="1.0" encoding="UTF-8"?>
<x:sst xmlns:x="${MAIN}" count="5" uniqueCount="5">
  <x:si><x:t>SKU</x:t></x:si>
  <x:si><x:t>Title</x:t></x:si>
  <x:si><x:r><x:rPr><x:b/></x:rPr><x:t xml:space="preserve">Silk </x:t></x:r><x:r><x:t>Saree</x:t></x:r><x:rPh sb="0" eb="1"><x:t>ignored</x:t></x:rPh></x:si>
  <x:si><x:t>Line one_x000D_
Line two</x:t></x:si>
  <x:si><x:t>Category</x:t></x:si>
</x:sst>`);
  zip.file('xl/worksheets/info.xml', `<?xml version="1.0" encoding="UTF-8"?>
<x:worksheet xmlns:x="${MAIN}"><x:sheetData><x:row r="1"><x:c r="A1" t="inlineStr"><x:is><x:t>Hidden helper sheet</x:t></x:is></x:c></x:row></x:sheetData></x:worksheet>`);

  const inline = (ref, text) => `<x:c${ref ? ` r="${ref}"` : ''} t="inlineStr"><x:is><x:t>${text}</x:t></x:is></x:c>`;
  const headerNames = ['Gender', 'Price', 'Sale price', 'Stock', 'Sizes', 'Colors', 'Image URLs', 'Description', 'Hidden'];
  const header = [
    '<x:c r="A1" t="s"><x:v>0</x:v></x:c>',
    '<x:c r="B1" t="s"><x:v>1</x:v></x:c>',
    '<x:c r="C1" t="s"><x:v>4</x:v></x:c>',
    ...headerNames.map((name, i) => inline(`${String.fromCharCode(68 + i)}1`, name)),
    inline('N1', 'Notes'),
  ].join('');
  // Row 2: no row number and no cell references (positions are counted).
  const row2 = [
    inline(null, 'BF-SAREE-01'),
    '<x:c t="s"><x:v>2</x:v></x:c>',
    inline(null, 'Sarees'),
    '<x:c t="inlineStr"><x:is><x:r><x:t>Wo</x:t></x:r><x:r><x:t>men</x:t></x:r></x:is></x:c>',
    '<x:c s="1"><x:v>4999</x:v></x:c>',
    '<x:c t="str"><x:f>E2*0.9</x:f><x:v>4499.1</x:v></x:c>',
    '<x:c t="e"><x:v>#N/A</x:v></x:c>',
    inline(null, 'Free Size'),
    inline(null, 'Red #B91C1C'),
    inline(null, 'https://example.com/saree.jpg'),
    '<x:c t="s"><x:v>3</x:v></x:c>',
    '<x:c t="b"><x:v>0</x:v></x:c>',
  ].join('');
  // Row 4 (row 3 left out): references with a gap in column M.
  const row4 = [
    inline('A4', 'BF-SAREE-02'),
    '<x:c r="B4" t="str"><x:v>Cotton Saree</x:v></x:c>',
    inline('C4', 'Sarees'),
    inline('D4', 'Women'),
    '<x:c r="E4" s="3"><x:v>1999.5</x:v></x:c>',
    '<x:c r="F4" s="1"/>',
    '<x:c r="G4"><x:v>7</x:v></x:c>',
    inline('H4', 'S, M'),
    inline('I4', 'Teal'),
    inline('J4', 'https://example.com/cotton-saree.jpg'),
    '<x:c r="L4" t="b"><x:v>1</x:v></x:c>',
    inline('N4', 'restock soon'),
  ].join('');
  const row5 = [
    inline('A5', 'BF-SAREE-03'),
    inline('B5', 'Georgette Saree'),
    inline('C5', 'sarees'),
    inline('D5', 'F'),
    '<x:c r="E5"><x:v>2999</x:v></x:c>',
    '<x:c r="G5"><x:f t="shared" ref="G5:G6" si="0">G4+1</x:f><x:v>8</x:v></x:c>',
    inline('H5', 'Free Size'),
    inline('I5', 'Wine'),
    inline('J5', 'https://example.com/georgette.jpg'),
    `<x:c r="N5" s="2"><x:v>${serial(2026, 10, 1)}</x:v></x:c>`,
  ].join('');
  const row6 = [
    inline('A6', 'BF-SAREE-04'),
    '<x:c r="G6"><x:f t="shared" si="0"/><x:v>9</x:v></x:c>',
  ].join('');
  const row7 = '<x:c r="A7" t="inlineStr"><x:is><x:t xml:space="preserve">   </x:t></x:is></x:c>';
  zip.file('xl/worksheets/data.xml', `<?xml version="1.0" encoding="UTF-8"?>
<x:worksheet xmlns:x="${MAIN}" xmlns:r="${REL}">
  <x:sheetData>
    <x:row r="1">${header}</x:row>
    <x:row>${row2}</x:row>
    <x:row r="4">${row4}</x:row>
    <x:row r="5">${row5}</x:row>
    <x:row r="6">${row6}</x:row>
    <x:row r="7">${row7}</x:row>
    <x:row r="8"/>
  </x:sheetData>
  <x:mergeCells count="0"/>
</x:worksheet>`);
  writeFileSync(out('handmade_products.xlsx'), await zip.generateAsync({ type: 'nodebuffer', compression: 'DEFLATE' }));
}

// No styles part, no shared strings, the 1904 date system.
async function minimal1904Fixture() {
  const zip = new JSZip();
  zip.file('[Content_Types].xml', `<?xml version="1.0" encoding="UTF-8"?>
<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">
<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>
<Default Extension="xml" ContentType="application/xml"/>
<Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>
<Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>
</Types>`);
  zip.file('_rels/.rels', `<?xml version="1.0" encoding="UTF-8"?>
<Relationships xmlns="${PKG}"><Relationship Id="rId1" Type="${REL}/officeDocument" Target="xl/workbook.xml"/></Relationships>`);
  zip.file('xl/workbook.xml', `<?xml version="1.0" encoding="UTF-8"?>
<workbook xmlns="${MAIN}" xmlns:r="${REL}"><workbookPr date1904="1"/><sheets><sheet name="Sheet One" sheetId="1" r:id="rId1"/></sheets></workbook>`);
  zip.file('xl/_rels/workbook.xml.rels', `<?xml version="1.0" encoding="UTF-8"?>
<Relationships xmlns="${PKG}"><Relationship Id="rId1" Type="${REL}/worksheet" Target="worksheets/sheet1.xml"/></Relationships>`);
  zip.file('xl/worksheets/sheet1.xml', `<?xml version="1.0" encoding="UTF-8"?>
<worksheet xmlns="${MAIN}"><sheetData>
<row r="1"><c r="A1" t="inlineStr"><is><t>SKU</t></is></c><c r="B1" t="inlineStr"><is><t>Stock</t></is></c><c r="C1" t="inlineStr"><is><t>Price</t></is></c></row>
<row r="2"><c r="A2" t="inlineStr"><is><t>BF-001</t></is></c><c r="B2"><v>5</v></c><c r="C2"><v>1.2E-7</v></c></row>
</sheetData></worksheet>`);
  writeFileSync(out('minimal_no_styles.xlsx'), await zip.generateAsync({ type: 'nodebuffer', compression: 'DEFLATE' }));
}

await exceljsFixture();
sheetjsFixture();
await handmadeFixture();
await minimal1904Fixture();
console.log('fixtures written to', outDir);
