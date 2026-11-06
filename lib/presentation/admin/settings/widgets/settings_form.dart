import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Amount fields of the admin Settings forms.
class SettingsAmounts {
  SettingsAmounts._();

  /// "99", "1,499.50" or "₹ 500" as a number; null for an empty field.
  /// Throws [FormatException] for anything else.
  static double ? parse(String text) {
    var cleaned = text.replaceAll(RegExp(r'[₹,\s]'), '');
    if (cleaned.isEmpty) return null;
    var value = double.tryParse(cleaned);
    if (value == null || !value.isFinite || value < 0) throw const FormatException('Not an amount');
    return value;
  }

  /// "99" or "99.5" (no trailing ".0"); empty for null.
  static String format(double ? value) {
    if (value == null) return '';
    return value == value.roundToDouble() ? value.toStringAsFixed(0) : value.toString();
  }

  static final formatters = [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))];
}

/// A labelled text field of the admin Settings forms.
class SettingsField extends StatelessWidget {
  final TextEditingController controller;
  final String label;
  final String ? helper;
  final String ? error;
  final bool amount;
  final TextInputType ? keyboard;
  final Key ? fieldKey;

  const SettingsField({
    required this.controller,
    required this.label,
    this.helper,
    this.error,
    this.amount = false,
    this.keyboard,
    this.fieldKey,
    super.key
  });

  @override
  Widget build(BuildContext context) {
    return TextField(
      key: fieldKey,
      controller: controller,
      keyboardType: amount ? const TextInputType.numberWithOptions(decimal: true) : keyboard,
      inputFormatters: amount ? SettingsAmounts.formatters : null,
      decoration: InputDecoration(
        labelText: label,
        helperText: helper,
        helperMaxLines: 3,
        errorText: error,
        errorMaxLines: 3,
        prefixText: amount ? '₹ ' : null,
      ),
    );
  }
}
