import 'package:babli_fashion/core/configs/theme/theme_extensions.dart';
import 'package:flutter/material.dart';

class AdminLoadingView extends StatelessWidget {
  final String ? message;
  const AdminLoadingView({this.message, super.key});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          CircularProgressIndicator(color: context.palette.primary),
          if (message != null) ...[
            const SizedBox(height: 16),
            Text(message!, style: TextStyle(color: context.palette.textMuted)),
          ],
        ],
      ),
    );
  }
}

class AdminErrorView extends StatelessWidget {
  final String message;
  final VoidCallback ? onRetry;

  /// Another way forward shown below "Try again" (e.g. "Choose another file").
  final Widget ? action;

  const AdminErrorView({
    required this.message,
    this.onRetry,
    this.action,
    super.key
  });

  @override
  Widget build(BuildContext context) {
    var palette = context.palette;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.error_outline_rounded, size: 48, color: palette.danger),
            const SizedBox(height: 16),
            Text(
              message,
              textAlign: TextAlign.center,
              style: TextStyle(color: palette.textPrimary, fontSize: 16),
            ),
            if (onRetry != null) ...[
              const SizedBox(height: 20),
              OutlinedButton.icon(
                onPressed: onRetry,
                icon: const Icon(Icons.refresh_rounded),
                label: const Text('Try again'),
              ),
            ],
            if (action != null) ...[
              SizedBox(height: onRetry != null ? 8 : 20),
              action!,
            ],
          ],
        ),
      ),
    );
  }
}

class AdminEmptyView extends StatelessWidget {
  final IconData icon;
  final String title;
  final String ? message;
  final Widget ? action;

  const AdminEmptyView({
    required this.icon,
    required this.title,
    this.message,
    this.action,
    super.key
  });

  @override
  Widget build(BuildContext context) {
    var palette = context.palette;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                color: palette.secondBackground,
                shape: BoxShape.circle,
              ),
              child: Icon(icon, size: 36, color: palette.textMuted),
            ),
            const SizedBox(height: 16),
            Text(
              title,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: palette.textPrimary,
                fontSize: 18,
                fontWeight: FontWeight.w700,
              ),
            ),
            if (message != null) ...[
              const SizedBox(height: 8),
              Text(
                message!,
                textAlign: TextAlign.center,
                style: TextStyle(color: palette.textMuted),
              ),
            ],
            if (action != null) ...[
              const SizedBox(height: 20),
              action!,
            ],
          ],
        ),
      ),
    );
  }
}
