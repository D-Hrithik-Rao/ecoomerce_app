import 'package:babli_fashion/core/configs/theme/theme_extensions.dart';
import 'package:babli_fashion/domain/admin/product_draft_validator.dart';
import 'package:flutter/material.dart';

import '../admin_form_theme.dart';

const _sizePresets = ['S', 'M', 'L', 'XL', 'XXL'];

/// Size chips with remove buttons, quick-add presets and a custom entry.
class ProductSizesField extends StatefulWidget {
  final List<String> sizes;
  final String ? errorText;

  /// Returns an error message when the size can't be added.
  final String? Function(String size) onAdd;
  final ValueChanged<int> onRemove;

  const ProductSizesField({
    required this.sizes,
    required this.errorText,
    required this.onAdd,
    required this.onRemove,
    super.key
  });

  @override
  State<ProductSizesField> createState() => _ProductSizesFieldState();
}

class _ProductSizesFieldState extends State<ProductSizesField> {
  final TextEditingController _custom = TextEditingController();
  String ? _customError;

  @override
  void dispose() {
    _custom.dispose();
    super.dispose();
  }

  bool _has(String size) =>
    widget.sizes.any((existing) => existing.trim().toLowerCase() == size.toLowerCase());

  void _addPreset(String size) {
    var error = widget.onAdd(size);
    if (error != null) setState(() => _customError = error);
  }

  void _addCustom() {
    var error = widget.onAdd(_custom.text);
    setState(() => _customError = error);
    if (error == null) _custom.clear();
  }

  @override
  Widget build(BuildContext context) {
    var palette = context.palette;
    var full = widget.sizes.length >= ProductDraftValidator.maxSizes;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const AdminHint('Customers pick one of these on the product page. The first size is selected by default.'),
        const SizedBox(height: 12),
        if (widget.sizes.isEmpty)
          Text('No sizes yet.', style: TextStyle(color: palette.textMuted))
        else
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (var i = 0; i < widget.sizes.length; i++)
                InputChip(
                  label: Text(widget.sizes[i]),
                  onDeleted: () => widget.onRemove(i),
                  deleteButtonTooltipMessage: 'Remove ${widget.sizes[i]}',
                ),
            ],
          ),
        AdminFieldError(widget.errorText),
        const SizedBox(height: 16),
        Text(
          'Quick add',
          style: TextStyle(color: palette.textMuted, fontSize: 13, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (var preset in _sizePresets)
              ActionChip(
                avatar: Icon(_has(preset) ? Icons.check_rounded : Icons.add_rounded, size: 16),
                label: Text(preset),
                tooltip: _has(preset) ? '$preset is added' : 'Add size $preset',
                onPressed: _has(preset) || full ? null : () => _addPreset(preset),
              ),
          ],
        ),
        const SizedBox(height: 16),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: TextField(
                controller: _custom,
                enabled: !full,
                maxLength: ProductDraftValidator.maxSizeLength,
                textInputAction: TextInputAction.done,
                style: TextStyle(color: palette.textPrimary),
                decoration: InputDecoration(
                  labelText: 'Custom size',
                  hintText: 'e.g. 32, 6-7Y, Free size',
                  errorText: _customError,
                  counterText: '',
                  isDense: true,
                ),
                onChanged: (_) {
                  if (_customError != null) setState(() => _customError = null);
                },
                onSubmitted: (_) => _addCustom(),
              ),
            ),
            const SizedBox(width: 8),
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: OutlinedButton(
                onPressed: full ? null : _addCustom,
                style: OutlinedButton.styleFrom(minimumSize: const Size(64, 48)),
                child: const Text('Add'),
              ),
            ),
          ],
        ),
        if (full)
          const Padding(
            padding: EdgeInsets.only(top: 8),
            child: AdminHint('Maximum of ${ProductDraftValidator.maxSizes} sizes reached.'),
          ),
      ],
    );
  }
}
