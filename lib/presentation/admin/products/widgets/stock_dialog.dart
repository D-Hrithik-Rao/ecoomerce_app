import 'package:babli_fashion/core/configs/theme/theme_extensions.dart';
import 'package:babli_fashion/presentation/admin/widgets/admin_form_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Largest stock value the dialog accepts.
const maxStockValue = 9999999;

/// Asks for a whole number of units (0 or more). Returns null when dismissed.
Future<int?> showStockDialog(
  BuildContext context, {
  required String title,
  String ? message,
  int ? initialValue,
  String confirmLabel = 'Save',
}) {
  return showDialog<int>(
    context: context,
    builder: (_) => _StockDialog(
      title: title,
      message: message,
      initialValue: initialValue,
      confirmLabel: confirmLabel,
    ),
  );
}

class _StockDialog extends StatefulWidget {
  final String title;
  final String ? message;
  final int ? initialValue;
  final String confirmLabel;

  const _StockDialog({
    required this.title,
    required this.message,
    required this.initialValue,
    required this.confirmLabel,
  });

  @override
  State<_StockDialog> createState() => _StockDialogState();
}

class _StockDialogState extends State<_StockDialog> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.initialValue?.toString() ?? '',
  );
  String ? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    var text = _controller.text.trim();
    var value = int.tryParse(text);
    if (text.isEmpty) {
      setState(() => _error = 'Enter the number of units (0 or more).');
      return;
    }
    if (value == null || value < 0) {
      setState(() => _error = 'Enter a whole number, 0 or more.');
      return;
    }
    if (value > maxStockValue) {
      setState(() => _error = 'Enter at most $maxStockValue units.');
      return;
    }
    Navigator.of(context).pop(value);
  }

  @override
  Widget build(BuildContext context) {
    var palette = context.palette;
    // AdminFormTheme gives the field a fill and outline that stand out from
    // the dialog surface; without it the field is invisible in the dark theme.
    return AdminFormTheme(child: AlertDialog(
      title: Text(widget.title),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (widget.message != null) ...[
              Text(widget.message!),
              const SizedBox(height: 16),
            ],
            TextField(
              controller: _controller,
              autofocus: true,
              cursorColor: palette.primary,
              keyboardType: TextInputType.number,
              textInputAction: TextInputAction.done,
              inputFormatters: [
                FilteringTextInputFormatter.digitsOnly,
                LengthLimitingTextInputFormatter(7),
              ],
              style: TextStyle(color: palette.textPrimary),
              decoration: InputDecoration(
                hintText: 'Units in stock',
                errorText: _error,
                suffixText: 'units',
                suffixStyle: TextStyle(color: palette.textMuted),
              ),
              onChanged: (_) {
                if (_error != null) setState(() => _error = null);
              },
              onSubmitted: (_) => _submit(),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _submit,
          child: Text(widget.confirmLabel),
        ),
      ],
    ));
  }
}
