import 'package:babli_fashion/core/configs/theme/app_palette.dart';
import 'package:babli_fashion/core/configs/theme/theme_extensions.dart';
import 'package:flutter/material.dart';

import 'admin_form_theme.dart';

/// Floating snackbar for the result of an admin action.
void showAdminMessage(BuildContext context, String message, {bool isError = false}) {
  var palette = context.palette;
  // Snackbars are dark in both themes, so the status icons use the dark
  // palette's bright variants for contrast.
  const onDark = AppPalette.dark;
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        backgroundColor: context.isDarkMode ? palette.secondBackground : palette.snackBarBackground,
        content: Row(
          children: [
            Icon(
              isError ? Icons.error_outline_rounded : Icons.check_circle_outline_rounded,
              color: isError ? onDark.danger : onDark.success,
            ),
            const SizedBox(width: 12),
            Expanded(child: Text(message)),
          ],
        ),
      ),
    );
}

/// Asks for confirmation. When [requiredText] is set, the confirm button is
/// enabled only after the admin types exactly that text (for destructive
/// actions such as deleting an account).
Future<bool> showConfirmDialog(
  BuildContext context, {
  required String title,
  required String message,
  String confirmLabel = 'Confirm',
  String cancelLabel = 'Cancel',
  bool destructive = false,
  String ? requiredText,
}) async {
  var result = await showDialog<bool>(
    context: context,
    builder: (_) => _ConfirmDialog(
      title: title,
      message: message,
      confirmLabel: confirmLabel,
      cancelLabel: cancelLabel,
      destructive: destructive,
      requiredText: requiredText,
    ),
  );
  return result ?? false;
}

class _ConfirmDialog extends StatefulWidget {
  final String title;
  final String message;
  final String confirmLabel;
  final String cancelLabel;
  final bool destructive;
  final String ? requiredText;

  const _ConfirmDialog({
    required this.title,
    required this.message,
    required this.confirmLabel,
    required this.cancelLabel,
    required this.destructive,
    required this.requiredText,
  });

  @override
  State<_ConfirmDialog> createState() => _ConfirmDialogState();
}

class _ConfirmDialogState extends State<_ConfirmDialog> {
  final TextEditingController _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  bool get _canConfirm =>
    widget.requiredText == null || _controller.text.trim() == widget.requiredText;

  @override
  Widget build(BuildContext context) {
    var palette = context.palette;
    return AdminFormTheme(child: AlertDialog(
      title: Text(widget.title),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(widget.message),
            if (widget.requiredText != null) ...[
              const SizedBox(height: 16),
              Text(
                'Type "${widget.requiredText}" to confirm.',
                style: TextStyle(color: palette.textMuted, fontSize: 13),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _controller,
                autofocus: true,
                cursorColor: palette.primary,
                onChanged: (_) => setState(() {}),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: Text(widget.cancelLabel),
        ),
        FilledButton(
          style: widget.destructive
            ? FilledButton.styleFrom(
                backgroundColor: palette.danger,
                // The page background reads well on danger in both themes
                // (dark text on light red, white text on dark red).
                foregroundColor: palette.background,
              )
            : null,
          onPressed: _canConfirm ? () => Navigator.of(context).pop(true) : null,
          child: Text(widget.confirmLabel),
        ),
      ],
    ));
  }
}

/// Asks for a short free-text value (e.g. a cancellation reason). Returns
/// null when dismissed.
Future<String?> showTextInputDialog(
  BuildContext context, {
  required String title,
  String ? message,
  String hint = '',
  String confirmLabel = 'Save',
  bool required = false,
  int maxLength = 200,
}) {
  return showDialog<String>(
    context: context,
    builder: (_) => _TextInputDialog(
      title: title,
      message: message,
      hint: hint,
      confirmLabel: confirmLabel,
      required: required,
      maxLength: maxLength,
    ),
  );
}

class _TextInputDialog extends StatefulWidget {
  final String title;
  final String ? message;
  final String hint;
  final String confirmLabel;
  final bool required;
  final int maxLength;

  const _TextInputDialog({
    required this.title,
    required this.message,
    required this.hint,
    required this.confirmLabel,
    required this.required,
    required this.maxLength,
  });

  @override
  State<_TextInputDialog> createState() => _TextInputDialogState();
}

class _TextInputDialogState extends State<_TextInputDialog> {
  final TextEditingController _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    var canSave = !widget.required || _controller.text.trim().isNotEmpty;
    return AdminFormTheme(child: AlertDialog(
      title: Text(widget.title),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (widget.message != null) ...[
            Text(widget.message!),
            const SizedBox(height: 12),
          ],
          TextField(
            controller: _controller,
            autofocus: true,
            cursorColor: context.palette.primary,
            maxLength: widget.maxLength,
            minLines: 1,
            maxLines: 3,
            decoration: InputDecoration(hintText: widget.hint),
            onChanged: (_) => setState(() {}),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: canSave ? () => Navigator.of(context).pop(_controller.text.trim()) : null,
          child: Text(widget.confirmLabel),
        ),
      ],
    ));
  }
}
