import 'package:babli_fashion/domain/product/entities/color.dart';
import 'package:babli_fashion/domain/product/product_gender.dart';

import '../product_color_presets.dart';

/// Color names the bulk import accepts without a hex code: the editor
/// presets plus [productImportExtraColors]. Names are matched ignoring case,
/// spaces and hyphens ("off-white" = "Off White"), and "Gray" is read as
/// "Grey". A matched name is stored with the spelling listed here.
class ProductImportColors {

  static const all = <(String, List<int>)>[...productColorPresets, ...productImportExtraColors];

  /// Every accepted name, presets first (listed in the template).
  static List<String> get names => [for (var (name, _) in all) name];

  static final Map<String, (String, List<int>)> _byKey = {
    for (var color in all) _key(color.$1): color,
  };

  static (String, List<int>) ? find(String name) => _byKey[_key(name)];

  static String _key(String name) {
    return name.toLowerCase().replaceAll(RegExp(r'[\s\-_]+'), '').replaceAll('gray', 'grey');
  }
}

/// Parsing of the cell texts of an import file. Every parser returns null
/// for a value it cannot read; the planner turns that into a message.
class ProductImportValues {

  static final _listSeparator = RegExp(r'[,;\r\n]+');
  static final _spaces = RegExp(r'\s+');

  /// Entries separated by commas, semicolons or new lines: trimmed, empty
  /// entries and case-insensitive duplicates dropped (the first spelling is
  /// kept).
  static List<String> splitList(String text) {
    var seen = <String>{};
    var values = <String>[];
    for (var part in text.split(_listSeparator)) {
      var value = part.trim();
      if (value.isEmpty || !seen.add(value.toLowerCase())) continue;
      values.add(value);
    }
    return values;
  }

  /// Inner whitespace (including line breaks) collapsed to single spaces.
  static String collapseSpaces(String text) => text.trim().replaceAll(_spaces, ' ');

  /// Lower case with collapsed spaces, to compare titles and category names.
  static String looseKey(String text) => collapseSpaces(text).toLowerCase();

  static final _currencyPrefix = RegExp(r'^(₹|rs\.?|inr)', caseSensitive: false);
  static final _currencySuffix = RegExp(r'(₹|rs\.?|inr)$', caseSensitive: false);
  // Digit groups end with a group of 3 ("1,299", "1,49,999"), so a decimal
  // comma ("149,50", "1,49") is refused instead of read as 14950 or 149.
  static final _plainNumber = RegExp(r'^(\d+|\d{1,3}(,\d{2,3})*,\d{3})(\.\d+)?$|^\.\d+$');
  static final _scientific = RegExp(r'^\d+(\.\d+)?[eE][+-]?\d+$');

  /// A number such as "799", "1,299.50" or "1,49,999" (Indian grouping).
  /// With [currency], a leading or trailing ₹, Rs, Rs. or INR and a trailing
  /// "/-" ("Rs. 799/-") are allowed too. Commas must group digits and the
  /// last group has 3 digits, so "12,5" and "149,50" are refused rather than
  /// guessed.
  static num ? parseNumber(String text, {bool currency = false}) {
    var (negative, value) = _numberText(text, currency: currency);
    num ? number;
    if (_plainNumber.hasMatch(value)) {
      number = num.tryParse(value.replaceAll(',', ''));
    } else if (_scientific.hasMatch(value)) {
      number = double.tryParse(value);
    }
    if (number == null || !number.isFinite) return null;
    return negative ? -number : number;
  }

  /// Digits after the decimal point of the number in [text], as
  /// [parseNumber] reads it: "₹1,299.50" -> 2, "Rs. 799" -> 0, "1.499" -> 3.
  static int decimalPlaces(String text, {bool currency = false}) {
    var (_, value) = _numberText(text, currency: currency);
    var dot = value.indexOf('.');
    if (dot < 0 || !_plainNumber.hasMatch(value)) return 0;
    return value.length - dot - 1;
  }

  /// Whether [text] is negative, and its number part without spaces, sign
  /// and (with [currency]) currency signs.
  static (bool, String) _numberText(String text, {required bool currency}) {
    // \s includes the no-break spaces spreadsheets put in formatted numbers.
    var value = text.replaceAll(RegExp(r'\s'), '');
    var negative = false;
    if (value.startsWith('-')) {
      negative = true;
      value = value.substring(1);
    }
    if (currency) {
      value = value.replaceFirst(_currencyPrefix, '');
      if (value.endsWith('/-')) value = value.substring(0, value.length - 2);
      value = value.replaceFirst(_currencySuffix, '');
      if (!negative && value.startsWith('-')) {
        // "₹-50"
        negative = true;
        value = value.substring(1);
      }
    }
    return (negative, value);
  }

  /// A [ProductGender] code: 1 = Men, 2 = Women, 3 = Unisex, 4 = Boys,
  /// 5 = Girls, 6 = Kids. Any case, punctuation ignored ("Men's", "BOYS").
  static int ? parseGender(String text) {
    switch (text.toLowerCase().replaceAll(RegExp('[^a-z0-9]'), '')) {
      case 'men':
      case 'mens':
      case 'man':
      case 'male':
      case 'gents':
      case 'gent':
      case 'm':
      case '1':
        return ProductGender.men;
      case 'women':
      case 'womens':
      case 'woman':
      case 'female':
      case 'f':
      case 'w':
      case 'ladies':
      case 'lady':
      case '2':
        return ProductGender.women;
      case 'unisex':
      case 'both':
      case '3':
        return ProductGender.unisex;
      case 'boys':
      case 'boy':
      case '4':
        return ProductGender.boys;
      case 'girls':
      case 'girl':
      case '5':
        return ProductGender.girls;
      case 'kids':
      case 'kid':
      case 'children':
      case 'child':
      case 'infant':
      case 'infants':
      case 'baby':
      case 'babies':
      case '6':
        return ProductGender.kids;
    }
    return null;
  }

  static final _placeholders = {'', 'nil', 'na', 'n/a', 'n.a', 'n.a.', 'null', 'none', '-', '--', '.', '#n/a'};

  /// Values an export writes for "nothing": empty, "(NIL)", "NA", "N/A",
  /// "NULL", "None", "-" (any case, brackets ignored). A column-matched
  /// (non-template) import treats these cells as empty.
  static bool isPlaceholder(String text) {
    var value = text.trim().toLowerCase();
    if (value.startsWith('(') && value.endsWith(')')) value = value.substring(1, value.length - 1).trim();
    return _placeholders.contains(value);
  }

  /// "KURTA PAJAMAS" -> "Kurta Pajamas", "NAVY BLUE/RED" -> "Navy Blue/Red".
  /// Text with lower-case letters is kept as typed.
  static String titleCase(String text) {
    var value = collapseSpaces(text);
    if (value != value.toUpperCase()) return value;
    return value.toLowerCase().replaceAllMapped(RegExp(r'(^|[^a-z0-9])([a-z])'), (m) => '${m[1]}${m[2]!.toUpperCase()}');
  }

  /// "01" -> "1", "007" -> "7", "00" -> "0"; other text unchanged.
  static String trimLeadingZeros(String text) {
    var value = text.trim();
    if (!RegExp(r'^\d{2,}$').hasMatch(value)) return value;
    var trimmed = value.replaceFirst(RegExp(r'^0+'), '');
    return trimmed.isEmpty ? '0' : trimmed;
  }

  /// Yes/No, Y/N, True/False, 1/0 (Excel booleans arrive as TRUE/FALSE).
  static bool ? parseYesNo(String text) {
    switch (text.trim().toLowerCase()) {
      case 'yes':
      case 'y':
      case 'true':
      case '1':
        return true;
      case 'no':
      case 'n':
      case 'false':
      case '0':
        return false;
    }
    return null;
  }

  static final _namedHex = RegExp(r'^(.*?)\(?\s*#([0-9a-fA-F]{6}|[0-9a-fA-F]{3})\s*\)?$');

  /// One entry of the Colors cell: "Black" (a known name, stored with its
  /// listed spelling), "Mint #98FF98" or "Mint (#98FF98)" (the typed name)
  /// or "#98FF98" (named after the code). Null for an unknown name or an
  /// invalid hex code; see [hasHexCode].
  static ProductColorEntity ? parseColor(String entry) {
    var text = collapseSpaces(entry);
    var match = _namedHex.firstMatch(text);
    if (match != null) {
      var hex = match.group(2)!.toUpperCase();
      if (hex.length == 3) hex = hex.split('').map((digit) => '$digit$digit').join();
      var rgb = [
        for (var i = 0; i < 6; i += 2) int.parse(hex.substring(i, i + 2), radix: 16),
      ];
      var name = match.group(1)!.trim();
      return ProductColorEntity(title: name.isEmpty ? '#$hex' : name, rgb: rgb);
    }
    if (hasHexCode(text)) return null;
    var known = ProductImportColors.find(text);
    if (known == null) return null;
    return ProductColorEntity(title: known.$1, rgb: List<int>.of(known.$2));
  }

  /// True when [entry] tries to give a hex code (an invalid one when
  /// [parseColor] returns null).
  static bool hasHexCode(String entry) => entry.contains('#');

  static final _linkSeparator = RegExp(r'[\s;]+');
  static final _commaBeforeLink = RegExp(r',(?=https?://)', caseSensitive: false);
  static final _linkTrim = RegExp('^[,"\'<>]+|[,"\'<>]+\$');

  /// Image links separated by commas, semicolons, spaces or new lines. A
  /// comma separates links only when the next link starts right after it
  /// (or after a space), so a comma inside a link is kept. Exact duplicates
  /// are dropped.
  static List<String> splitImageLinks(String text) {
    var links = <String>[];
    for (var token in text.split(_linkSeparator)) {
      for (var part in token.split(_commaBeforeLink)) {
        var link = part.replaceAll(_linkTrim, '');
        if (link.isNotEmpty && !links.contains(link)) links.add(link);
      }
    }
    return links;
  }

  /// A page that shows a file (Google Drive, Google Photos, Dropbox) rather
  /// than the image itself.
  static bool isSharePage(String link) {
    var uri = Uri.tryParse(link);
    if (uri == null) return false;
    var host = uri.host.toLowerCase();
    var path = uri.path.toLowerCase();
    if (host == 'drive.google.com') {
      return path.startsWith('/file/') || path.startsWith('/open') || path.startsWith('/drive/');
    }
    if (host == 'photos.app.goo.gl' || host == 'photos.google.com') return true;
    if (host == 'www.dropbox.com' || host == 'dropbox.com') {
      return uri.queryParameters['raw'] != '1' && uri.queryParameters['dl'] != '1';
    }
    return false;
  }
}
