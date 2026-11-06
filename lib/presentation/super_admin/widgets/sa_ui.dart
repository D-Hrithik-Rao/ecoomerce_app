import 'package:babli_fashion/core/configs/theme/theme_extensions.dart';
import 'package:babli_fashion/presentation/admin/widgets/admin_feedback.dart';
import 'package:babli_fashion/presentation/admin/widgets/admin_states.dart';
import 'package:babli_fashion/presentation/admin/widgets/status_chips.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

/// A readable message for a failed Super Admin action.
String describeSaError(Object error) {
  if (error is FirebaseAuthException) {
    switch (error.code) {
      case 'invalid-credential':
      case 'wrong-password':
      case 'user-not-found':
      case 'invalid-email':
        return 'Wrong email or password.';
      case 'too-many-requests':
        return 'Too many attempts. Wait a few minutes and try again.';
      case 'network-request-failed':
        return 'No connection. Check the network and try again.';
      case 'user-disabled':
        return 'This account is disabled.';
    }
    return error.message ?? error.code;
  }
  if (error is FirebaseException) {
    switch (error.code) {
      case 'permission-denied':
        return 'The server refused this change (permission denied). '
          'Check the values, and that this account is still an active Super Admin.';
      case 'unavailable':
        return 'The server is unreachable. Check the connection and try again.';
      case 'not-found':
        return 'The record was not found. It may have been changed elsewhere; reload and try again.';
    }
    return error.message ?? error.code;
  }
  return error.toString();
}

/// Runs [action], shows [success] or the error as a snackbar, and returns
/// whether it worked.
Future<bool> runSaAction(BuildContext context, Future<void> Function() action, {String ? success}) async {
  try {
    await action();
    if (success != null && context.mounted) showAdminMessage(context, success);
    return true;
  } catch (error) {
    if (context.mounted) showAdminMessage(context, describeSaError(error), isError: true);
    return false;
  }
}

/// Opens [uri] outside the app (mail, WhatsApp, browser).
Future<void> openExternal(BuildContext context, Uri uri) async {
  var opened = false;
  try {
    opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
  } catch (_) {
    opened = false;
  }
  if (!opened && context.mounted) {
    showAdminMessage(context, 'No app could open this link.', isError: true);
  }
}

/// Builds a stream with loading and error states from the admin kit.
class StreamView<T> extends StatelessWidget {
  final Stream<T> stream;
  final Widget Function(BuildContext context, T data) builder;
  final String ? loadingMessage;

  /// Compact (inline) states for use inside sections.
  final bool compact;

  const StreamView({
    required this.stream,
    required this.builder,
    this.loadingMessage,
    this.compact = false,
    super.key
  });

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<T>(
      stream: stream,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          var message = describeSaError(snapshot.error!);
          return compact
            ? Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text(message, style: TextStyle(color: context.palette.danger)),
              )
            : AdminErrorView(message: message);
        }
        // Nullable streams (a missing document) emit null as data.
        if (!snapshot.hasData && (snapshot.connectionState == ConnectionState.waiting || null is! T)) {
          return compact
            ? const Padding(
                padding: EdgeInsets.all(12),
                child: Center(child: SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2))),
              )
            : AdminLoadingView(message: loadingMessage);
        }
        return builder(context, snapshot.data as T);
      },
    );
  }
}

/// Scrollable page body with a readable maximum width.
class SaPageBody extends StatelessWidget {
  final List<Widget> children;
  final double maxWidth;

  const SaPageBody({required this.children, this.maxWidth = 1200, super.key});

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
      children: [
        Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: maxWidth),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: children,
            ),
          ),
        ),
      ],
    );
  }
}

/// Lays [children] out in a responsive grid of at least [minWidth] each.
class SaWrapGrid extends StatelessWidget {
  final List<Widget> children;
  final double minWidth;
  final double spacing;

  const SaWrapGrid({required this.children, this.minWidth = 200, this.spacing = 12, super.key});

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, constraints) {
      var columns = ((constraints.maxWidth + spacing) / (minWidth + spacing)).floor().clamp(1, 6);
      var width = (constraints.maxWidth - spacing * (columns - 1)) / columns;
      return Wrap(
        spacing: spacing,
        runSpacing: spacing,
        children: [for (var child in children) SizedBox(width: width, child: child)],
      );
    });
  }
}

// ------------------------------------------------------------------ Pills

class BusinessStatusPill extends StatelessWidget {
  final String status;
  final String lockMode;

  const BusinessStatusPill({required this.status, this.lockMode = '', super.key});

  @override
  Widget build(BuildContext context) {
    var palette = context.palette;
    if (status == 'locked') {
      return StatusPill(label: lockMode == 'all' ? 'Locked (store)' : 'Locked (admin)', color: palette.danger);
    }
    return StatusPill(label: 'Active', color: palette.success);
  }
}

class AmcStatePill extends StatelessWidget {
  final String state;
  const AmcStatePill({required this.state, super.key});

  @override
  Widget build(BuildContext context) {
    var palette = context.palette;
    switch (state) {
      case 'ok':
        return StatusPill(label: 'AMC OK', color: palette.success);
      case 'expiring':
        return StatusPill(label: 'Expiring', color: palette.warning);
      case 'expired':
        return StatusPill(label: 'Expired', color: palette.danger);
      default:
        return StatusPill(label: 'No AMC', color: palette.textMuted);
    }
  }
}

class PaymentStatusPill extends StatelessWidget {
  final String status;
  const PaymentStatusPill({required this.status, super.key});

  @override
  Widget build(BuildContext context) {
    var palette = context.palette;
    switch (status) {
      case 'paid':
        return StatusPill(label: 'Paid', color: palette.success);
      case 'partial':
        return StatusPill(label: 'Part paid', color: palette.warning);
      case 'unpaid':
        return StatusPill(label: 'Unpaid', color: palette.danger);
      default:
        return StatusPill(label: '—', color: palette.textMuted);
    }
  }
}

class KeyStatusPill extends StatelessWidget {
  final String status;
  const KeyStatusPill({required this.status, super.key});

  @override
  Widget build(BuildContext context) {
    var palette = context.palette;
    switch (status) {
      case 'unused':
        return StatusPill(label: 'Unused', color: palette.info);
      case 'used':
        return StatusPill(label: 'Used', color: palette.success);
      case 'revoked':
        return StatusPill(label: 'Revoked', color: palette.danger);
      case 'expired':
        return StatusPill(label: 'Expired', color: palette.warning);
      default:
        return StatusPill(label: status, color: palette.textMuted);
    }
  }
}

/// Muted helper text under form sections.
class SaHint extends StatelessWidget {
  final String text;
  const SaHint(this.text, {super.key});

  @override
  Widget build(BuildContext context) {
    return Text(text, style: TextStyle(color: context.palette.textMuted, fontSize: 13, height: 1.35));
  }
}
