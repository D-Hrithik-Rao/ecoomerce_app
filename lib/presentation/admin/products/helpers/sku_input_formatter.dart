import 'package:flutter/services.dart';

/// Upper-cases an SKU as it is typed and drops everything except letters,
/// digits and - _ . / (spaces included), keeping the cursor in place.
/// ProductDraftValidator still checks the full pattern when saving.
class SkuInputFormatter extends TextInputFormatter {
  static final _allowed = RegExp(r'^[A-Z0-9._/-]$');

  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) {
    var text = newValue.text;
    var buffer = StringBuffer();
    // kept[i]: characters kept from text[0..i), to move the selection.
    var kept = List<int>.filled(text.length + 1, 0);
    for (var i = 0; i < text.length; i++) {
      kept[i] = buffer.length;
      var upper = text[i].toUpperCase();
      if (_allowed.hasMatch(upper)) buffer.write(upper);
    }
    kept[text.length] = buffer.length;

    var cleaned = buffer.toString();
    if (cleaned == text) return newValue;
    int move(int offset) => offset < 0 ? offset : kept[offset.clamp(0, text.length)];
    return TextEditingValue(
      text: cleaned,
      selection: TextSelection(
        baseOffset: move(newValue.selection.baseOffset),
        extentOffset: move(newValue.selection.extentOffset),
      ),
    );
  }
}
