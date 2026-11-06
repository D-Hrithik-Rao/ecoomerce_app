import 'package:babli_fashion/core/configs/theme/theme_extensions.dart';
import 'package:babli_fashion/domain/admin/product_color_presets.dart';
import 'package:babli_fashion/domain/admin/product_draft_validator.dart';
import 'package:babli_fashion/domain/product/entities/color.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../admin_form_theme.dart';
import '../product_badges.dart';

/// Color rows (swatch, name, RGB) with edit/remove and an "Add color" button.
class ProductColorsField extends StatelessWidget {
  final List<ProductColorEntity> colors;
  final String ? errorText;
  final VoidCallback onAdd;
  final ValueChanged<int> onEdit;
  final ValueChanged<int> onRemove;

  const ProductColorsField({
    required this.colors,
    required this.errorText,
    required this.onAdd,
    required this.onEdit,
    required this.onRemove,
    super.key
  });

  @override
  Widget build(BuildContext context) {
    var palette = context.palette;
    var full = colors.length >= ProductDraftValidator.maxColors;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const AdminHint('Customers pick one of these on the product page. The first color is selected by default.'),
        const SizedBox(height: 8),
        if (colors.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Text('No colors yet.', style: TextStyle(color: palette.textMuted)),
          )
        else
          for (var i = 0; i < colors.length; i++)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Row(
                children: [
                  ColorSwatchDot(rgb: colors[i].rgb, size: 28),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          colors[i].title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: palette.textPrimary, fontWeight: FontWeight.w700),
                        ),
                        Text(
                          'RGB ${colors[i].rgb.join(', ')}',
                          style: TextStyle(color: palette.textMuted, fontSize: 12),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Edit ${colors[i].title}',
                    icon: Icon(Icons.edit_outlined, color: palette.icon),
                    onPressed: () => onEdit(i),
                  ),
                  IconButton(
                    tooltip: 'Remove ${colors[i].title}',
                    icon: Icon(Icons.close_rounded, color: palette.icon),
                    onPressed: () => onRemove(i),
                  ),
                ],
              ),
            ),
        AdminFieldError(errorText),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          onPressed: full ? null : onAdd,
          icon: const Icon(Icons.palette_outlined),
          label: const Text('Add color'),
        ),
        if (full)
          const Padding(
            padding: EdgeInsets.only(top: 8),
            child: AdminHint('Maximum of ${ProductDraftValidator.maxColors} colors reached.'),
          ),
      ],
    );
  }
}

/// Bottom sheet with the preset palette and a "Custom color" option.
/// Presets already used by the product (by name) are disabled.
Future<ProductColorEntity?> showAddColorSheet(
  BuildContext context, {
  required List<ProductColorEntity> existing,
}) {
  var palette = context.palette;
  bool used(String name) =>
    existing.any((color) => color.title.trim().toLowerCase() == name.toLowerCase());

  return showModalBottomSheet<ProductColorEntity>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    backgroundColor: palette.background,
    builder: (sheetContext) => SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Add a color',
              style: TextStyle(
                color: palette.textEmphasis,
                fontSize: 18,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Pick a preset or create a custom color.',
              style: TextStyle(color: palette.textMuted),
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (var (name, rgb) in productColorPresets)
                  ActionChip(
                    avatar: ColorSwatchDot(rgb: rgb, size: 18),
                    label: Text(name),
                    tooltip: used(name) ? '$name is already added' : 'Add $name',
                    onPressed: used(name)
                      ? null
                      : () => Navigator.of(sheetContext).pop(
                          ProductColorEntity(title: name, rgb: List.of(rgb)),
                        ),
                  ),
              ],
            ),
            const SizedBox(height: 20),
            OutlinedButton.icon(
              onPressed: () async {
                var custom = await showColorDialog(sheetContext);
                if (custom != null && sheetContext.mounted) {
                  Navigator.of(sheetContext).pop(custom);
                }
              },
              icon: const Icon(Icons.tune_rounded),
              label: const Text('Custom color'),
            ),
          ],
        ),
      ),
    ),
  );
}

/// Name + red/green/blue (0-255) dialog with a live swatch preview. Used for
/// custom colors and for editing an existing color.
Future<ProductColorEntity?> showColorDialog(
  BuildContext context, {
  ProductColorEntity ? initial,
}) {
  return showDialog<ProductColorEntity>(
    context: context,
    builder: (_) => AdminFormTheme(child: _ColorDialog(initial: initial)),
  );
}

class _ColorDialog extends StatefulWidget {
  final ProductColorEntity ? initial;

  const _ColorDialog({required this.initial});

  @override
  State<_ColorDialog> createState() => _ColorDialogState();
}

class _ColorDialogState extends State<_ColorDialog> {
  late final TextEditingController _name = TextEditingController(text: widget.initial?.title ?? '');
  late final List<TextEditingController> _channels = [
    for (var i = 0; i < 3; i++)
      TextEditingController(text: _initialChannel(i)),
  ];
  String ? _nameError;
  final List<String?> _channelErrors = [null, null, null];

  String _initialChannel(int index) {
    var rgb = widget.initial?.rgb;
    if (rgb == null || rgb.length != 3) return '0';
    return rgb[index].clamp(0, 255).toString();
  }

  @override
  void dispose() {
    _name.dispose();
    for (var controller in _channels) {
      controller.dispose();
    }
    super.dispose();
  }

  int? _channel(int index) {
    var value = int.tryParse(_channels[index].text.trim());
    if (value == null || value < 0 || value > 255) return null;
    return value;
  }

  void _submit() {
    var name = _name.text.trim();
    setState(() {
      _nameError = name.isEmpty ? 'Enter a color name.' : null;
      for (var i = 0; i < 3; i++) {
        _channelErrors[i] = _channel(i) == null ? '0-255' : null;
      }
    });
    if (_nameError != null || _channelErrors.any((error) => error != null)) return;
    Navigator.of(context).pop(ProductColorEntity(
      title: name,
      rgb: [_channel(0)!, _channel(1)!, _channel(2)!],
    ));
  }

  @override
  Widget build(BuildContext context) {
    var palette = context.palette;
    var preview = [_channel(0), _channel(1), _channel(2)];
    var valid = preview.every((value) => value != null);
    const labels = ['Red', 'Green', 'Blue'];

    return AlertDialog(
      title: Text(widget.initial == null ? 'Custom color' : 'Edit color'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                valid
                  ? ColorSwatchDot(rgb: [preview[0]!, preview[1]!, preview[2]!], size: 44)
                  : const ColorSwatchDot(rgb: [], size: 44),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    valid ? 'Preview' : 'Enter values from 0 to 255 to preview.',
                    style: TextStyle(color: palette.textMuted, fontSize: 13),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _name,
              autofocus: widget.initial == null,
              maxLength: ProductDraftValidator.maxColorNameLength,
              textCapitalization: TextCapitalization.words,
              style: TextStyle(color: palette.textPrimary),
              decoration: InputDecoration(
                labelText: 'Color name',
                hintText: 'e.g. Olive',
                errorText: _nameError,
              ),
              onChanged: (_) {
                if (_nameError != null) setState(() => _nameError = null);
              },
            ),
            const SizedBox(height: 8),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (var i = 0; i < 3; i++) ...[
                  if (i > 0) const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: _channels[i],
                      keyboardType: TextInputType.number,
                      inputFormatters: [
                        FilteringTextInputFormatter.digitsOnly,
                        LengthLimitingTextInputFormatter(3),
                      ],
                      style: TextStyle(color: palette.textPrimary),
                      decoration: InputDecoration(
                        labelText: labels[i],
                        errorText: _channelErrors[i],
                        isDense: true,
                      ),
                      onChanged: (_) => setState(() => _channelErrors[i] = null),
                    ),
                  ),
                ],
              ],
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
          child: Text(widget.initial == null ? 'Add color' : 'Save'),
        ),
      ],
    );
  }
}
