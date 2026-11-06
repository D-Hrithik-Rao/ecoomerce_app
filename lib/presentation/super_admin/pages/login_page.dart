import 'package:babli_fashion/common/widgets/theme/theme_mode_selector.dart';
import 'package:babli_fashion/core/configs/theme/theme_extensions.dart';
import 'package:babli_fashion/core/di/locator.dart';
import 'package:babli_fashion/presentation/admin/widgets/admin_form_theme.dart';
import 'package:babli_fashion/presentation/admin/widgets/admin_notice.dart';
import 'package:flutter/material.dart';

import '../session/super_admin_session.dart';
import '../widgets/sa_shell.dart';
import '../widgets/sa_ui.dart';

/// Email and password sign-in with a project-level account.
class SuperAdminLoginPage extends StatefulWidget {
  const SuperAdminLoginPage({super.key});

  @override
  State<SuperAdminLoginPage> createState() => _SuperAdminLoginPageState();
}

class _SuperAdminLoginPageState extends State<SuperAdminLoginPage> {
  final _formKey = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _busy = false;
  bool _obscure = true;
  String ? _error;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await sl<SuperAdminSession>().signIn(_email.text, _password.text);
    } catch (error) {
      if (mounted) setState(() => _error = describeSaError(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    var palette = context.palette;
    var session = sl<SuperAdminSession>();
    return Scaffold(
      appBar: AppBar(
        backgroundColor: palette.background,
        surfaceTintColor: Colors.transparent,
        actions: const [ThemeToggleButton(), SizedBox(width: 4)],
      ),
      body: Column(
        children: [
          Expanded(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(24),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 420),
                  child: AdminFormTheme(
                    child: Form(
                      key: _formKey,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Icon(Icons.admin_panel_settings_rounded, size: 48, color: palette.textEmphasis),
                          const SizedBox(height: 12),
                          Text(
                            'Super Admin',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: palette.textEmphasis, fontSize: 26, fontWeight: FontWeight.w700),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            'Sign in with your platform account.',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: palette.textMuted),
                          ),
                          const SizedBox(height: 24),
                          ListenableBuilder(
                            listenable: session,
                            builder: (context, _) {
                              var message = session.message;
                              if (message == null) return const SizedBox.shrink();
                              return Padding(
                                padding: const EdgeInsets.only(bottom: 16),
                                child: AdminNotice(
                                  key: const ValueKey('not-super-admin'),
                                  title: 'Not a Super Admin',
                                  message: message,
                                  icon: Icons.block_rounded,
                                  color: palette.danger,
                                ),
                              );
                            },
                          ),
                          TextFormField(
                            key: const ValueKey('login-email'),
                            controller: _email,
                            keyboardType: TextInputType.emailAddress,
                            autofillHints: const [AutofillHints.email],
                            decoration: const InputDecoration(labelText: 'Email', prefixIcon: Icon(Icons.mail_outline_rounded)),
                            validator: (v) => (v ?? '').trim().isEmpty ? 'Enter your email' : null,
                          ),
                          const SizedBox(height: 12),
                          TextFormField(
                            key: const ValueKey('login-password'),
                            controller: _password,
                            obscureText: _obscure,
                            autofillHints: const [AutofillHints.password],
                            onFieldSubmitted: (_) => _submit(),
                            decoration: InputDecoration(
                              labelText: 'Password',
                              prefixIcon: const Icon(Icons.lock_outline_rounded),
                              suffixIcon: IconButton(
                                tooltip: _obscure ? 'Show password' : 'Hide password',
                                icon: Icon(_obscure ? Icons.visibility_outlined : Icons.visibility_off_outlined),
                                onPressed: () => setState(() => _obscure = !_obscure),
                              ),
                            ),
                            validator: (v) => (v ?? '').isEmpty ? 'Enter your password' : null,
                          ),
                          if (_error != null) ...[
                            const SizedBox(height: 12),
                            Text(_error!, style: TextStyle(color: palette.danger)),
                          ],
                          const SizedBox(height: 20),
                          FilledButton(
                            key: const ValueKey('login-submit'),
                            onPressed: _busy ? null : _submit,
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 12),
                              child: _busy
                                ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                                : const Text('Sign in'),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          const PlatformFooter(),
        ],
      ),
    );
  }
}
