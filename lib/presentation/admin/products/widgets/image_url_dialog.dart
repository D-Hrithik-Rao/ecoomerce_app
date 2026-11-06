import 'package:babli_fashion/core/configs/theme/theme_extensions.dart';
import 'package:babli_fashion/presentation/admin/widgets/admin_form_theme.dart';
import 'package:flutter/material.dart';

import '../helpers/form_values.dart';
import '../../widgets/admin_network_image.dart';

/// Asks for an http(s) image URL and shows a preview. Returns the trimmed URL,
/// or null when dismissed.
Future<String?> showImageUrlDialog(
  BuildContext context, {
  String title = 'Add image URL',
  String ? message,
  String confirmLabel = 'Add image',
}) {
  return showDialog<String>(
    context: context,
    builder: (_) => _ImageUrlDialog(
      title: title,
      message: message,
      confirmLabel: confirmLabel,
    ),
  );
}

class _ImageUrlDialog extends StatefulWidget {
  final String title;
  final String ? message;
  final String confirmLabel;

  const _ImageUrlDialog({
    required this.title,
    required this.message,
    required this.confirmLabel,
  });

  @override
  State<_ImageUrlDialog> createState() => _ImageUrlDialogState();
}

class _ImageUrlDialogState extends State<_ImageUrlDialog> {
  final TextEditingController _controller = TextEditingController();
  String ? _error;
  String _preview = '';

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _onChanged(String value) {
    var valid = validateImageUrl(value) == null;
    setState(() {
      _error = null;
      _preview = valid ? value.trim() : '';
    });
  }

  void _submit() {
    var error = validateImageUrl(_controller.text);
    if (error != null) {
      setState(() => _error = error);
      return;
    }
    Navigator.of(context).pop(_controller.text.trim());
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
            Text(widget.message ?? 'Paste a direct link to a JPEG, PNG, WebP or GIF image.'),
            const SizedBox(height: 16),
            TextField(
              controller: _controller,
              autofocus: true,
              cursorColor: palette.primary,
              keyboardType: TextInputType.url,
              textInputAction: TextInputAction.done,
              autocorrect: false,
              style: TextStyle(color: palette.textPrimary),
              decoration: InputDecoration(
                hintText: 'https://example.com/image.jpg',
                errorText: _error,
                errorMaxLines: 3,
                prefixIcon: Icon(Icons.link_rounded, color: palette.iconMuted),
              ),
              onChanged: _onChanged,
              onSubmitted: (_) => _submit(),
            ),
            if (_preview.isNotEmpty) ...[
              const SizedBox(height: 16),
              Row(
                children: [
                  AdminNetworkImage(url: _preview, width: 72, height: 72),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      'Preview. If it does not load here, customers will not see it either.',
                      style: TextStyle(color: palette.textMuted, fontSize: 12),
                    ),
                  ),
                ],
              ),
            ],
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
