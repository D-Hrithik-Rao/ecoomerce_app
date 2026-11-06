// Opens a bulk upload template (or any products workbook) with ExcelJS and
// SheetJS and prints what they see: sheets, header, fills, widths, the
// frozen header, drop-down lists and the Instructions sheet. A quick check
// that spreadsheet apps other than the app's own reader accept the file.
//
// Usage, from this folder (after npm install):
//   node check_template.mjs <file.xlsx>
import { createRequire } from 'node:module';
import { readFileSync } from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const here = path.dirname(fileURLToPath(import.meta.url));
const modulesDir = path.resolve(process.env.FIXTURE_MODULES_DIR || here);
const file = process.argv[2];
if (!file) throw new Error('usage: node check_template.mjs <file.xlsx>');
const require = createRequire(path.join(modulesDir, 'package.json'));
const ExcelJS = require('exceljs');
const XLSX = require('xlsx');

const wb = new ExcelJS.Workbook();
await wb.xlsx.load(readFileSync(file));
console.log('ExcelJS sheets:', wb.worksheets.map((ws) => ws.name));
const products = wb.getWorksheet('Products');
console.log('rowCount', products.rowCount, 'actualRowCount', products.actualRowCount);
console.log('header', products.getRow(1).values.slice(1));
console.log('A1 fill', JSON.stringify(products.getCell('A1').fill), 'bold', products.getCell('A1').font?.bold);
console.log('F1 fill', JSON.stringify(products.getCell('F1').fill));
console.log('widths', products.columns.map((c) => c.width));
console.log('col A numFmt', products.getColumn(1).numFmt, 'col E numFmt', products.getColumn(5).numFmt);
console.log('views', JSON.stringify(products.views));
console.log('validations D2', JSON.stringify(products.dataValidations.find('D2')));
console.log('validations C5', JSON.stringify(products.dataValidations.find('C5')));
const instructions = wb.getWorksheet('Instructions');
console.log('instructions rows', instructions.actualRowCount, 'first', instructions.getCell('A1').value);

const book = XLSX.read(readFileSync(file));
console.log('SheetJS sheets:', book.SheetNames);
const rows = XLSX.utils.sheet_to_json(book.Sheets.Products, { header: 1 });
console.log('SheetJS Products rows', rows.length, rows[0]);
const ins = XLSX.utils.sheet_to_json(book.Sheets.Instructions, { header: 1 });
console.log('SheetJS Instructions rows', ins.length);
console.log(ins.slice(0, 24).map((r) => r.join(' | ')).join('\n'));
