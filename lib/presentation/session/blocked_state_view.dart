import 'package:babli_fashion/core/configs/theme/theme_extensions.dart';
import 'package:flutter/material.dart';

/// Runs a blocked-screen action; [context] is the view's context.
typedef BlockedStateCallback = Future<void> Function(BuildContext context);

/// An extra button of a [BlockedStateView].
class BlockedStateAction {
  final String label;
  final BlockedStateCallback onPressed;

  const BlockedStateAction({required this.label, required this.onPressed});
}

/// Full-screen "you can't go further" view: an icon, a title, a message and
/// up to three kinds of buttons, in this order: [actions], "Refresh access"
/// ([onRefreshAccess]: force a token refresh, then resolve the session
/// again) and "Sign out" ([onSignOut]). The first button is the filled
/// primary one. Buttons are disabled while an action runs.
///
/// It imports no app pages, so the store app, the admin widget kit and the
/// Super Admin app can all use it; the callers decide what the buttons do.
class BlockedStateView extends StatefulWidget {
  final IconData icon;
  final String title;
  final String message;
  final List<BlockedStateAction> actions;
  final BlockedStateCallback ? onRefreshAccess;
  final String refreshLabel;
  final BlockedStateCallback ? onSignOut;
  final String signOutLabel;

  const BlockedStateView({
    required this.icon,
    required this.title,
    required this.message,
    this.actions = const [],
    this.onRefreshAccess,
    this.refreshLabel = 'Refresh access',
    this.onSignOut,
    this.signOutLabel = 'Sign out',
    super.key
  });

  @override
  State<BlockedStateView> createState() => _BlockedStateViewState();
}

class _BlockedStateViewState extends State<BlockedStateView> {
  bool _busy = false;

  Future<void> _run(BlockedStateCallback callback) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await callback(context);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    var palette = context.palette;
    var buttons = <BlockedStateAction>[
      ...widget.actions,
      if (widget.onRefreshAccess != null)
        BlockedStateAction(label: widget.refreshLabel, onPressed: widget.onRefreshAccess!),
      if (widget.onSignOut != null)
        BlockedStateAction(label: widget.signOutLabel, onPressed: widget.onSignOut!),
    ];
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(widget.icon, size: 56, color: palette.textMuted),
                const SizedBox(height: 16),
                Text(
                  widget.title,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: palette.textPrimary,
                    fontSize: 22,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  widget.message,
                  textAlign: TextAlign.center,
                  style: TextStyle(color: palette.textMuted),
                ),
                for (var i = 0; i < buttons.length; i++) ...[
                  SizedBox(height: i == 0 ? 24 : 8),
                  i == 0
                    ? FilledButton(
                        onPressed: _busy ? null : () => _run(buttons[i].onPressed),
                        child: Text(buttons[i].label),
                      )
                    : TextButton(
                        onPressed: _busy ? null : () => _run(buttons[i].onPressed),
                        child: Text(buttons[i].label),
                      ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
