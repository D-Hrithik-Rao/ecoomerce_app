import 'package:babli_fashion/common/widgets/appbar/app_bar.dart';
import 'package:babli_fashion/common/widgets/button/basic_app_button.dart';
import 'package:babli_fashion/core/configs/theme/theme_extensions.dart';
import 'package:babli_fashion/data/auth/models/admin_key_activation_req.dart';
import 'package:babli_fashion/presentation/auth/bloc/activate_admin_key_cubit.dart';
import 'package:babli_fashion/presentation/auth/widgets/auth_header.dart';
import 'package:babli_fashion/presentation/session/session_resolver.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

/// "Admin? Activate with key": creates an account in this store (or signs
/// in to the existing one) and turns it into an admin account with the
/// licence key the platform provider sent. Then opens the admin dashboard.
class ActivateAdminKeyPage extends StatefulWidget {
  final SessionResolver resolver;

  const ActivateAdminKeyPage({this.resolver = const SessionResolver(), super.key});

  @override
  State<ActivateAdminKeyPage> createState() => _ActivateAdminKeyPageState();
}

class _ActivateAdminKeyPageState extends State<ActivateAdminKeyPage> {
  final _keyCon = TextEditingController();
  final _nameCon = TextEditingController();
  final _emailCon = TextEditingController();
  final _passwordCon = TextEditingController();

  @override
  void dispose() {
    _keyCon.dispose();
    _nameCon.dispose();
    _emailCon.dispose();
    _passwordCon.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return BlocProvider(
      create: (context) => ActivateAdminKeyCubit(),
      child: BlocConsumer<ActivateAdminKeyCubit, ActivateAdminKeyState>(
        listener: (context, state) {
          var role = state.role;
          if (role != null) widget.resolver.afterSignIn(context, role);
        },
        builder: (context, state) {
          // No leaving while a request runs (its result would be lost). On
          // the verification step, back cancels it (signs out) first.
          return PopScope(
            canPop: !state.submitting && !state.verifying,
            onPopInvokedWithResult: (didPop, _) async {
              if (didPop || state.submitting || !state.verifying) return;
              var navigator = Navigator.of(context);
              await context.read<ActivateAdminKeyCubit>().cancelVerification();
              if (navigator.mounted) navigator.pop();
            },
            child: Scaffold(
              appBar: BasicAppbar(hideBack: state.submitting),
              body: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
                child: state.verifying ? _verifyStep(context, state) : _form(context, state),
              ),
            ),
          );
        },
      ),
    );
  }

  /// "Verify your email, then tap Continue" (keys bound to an email).
  Widget _verifyStep(BuildContext context, ActivateAdminKeyState state) {
    var palette = context.palette;
    return Column(
      key: const ValueKey('verify-email-step'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AuthHeader(
          title: 'Verify your email',
          subtitle: 'This key was issued for ${state.verifyEmail}. We sent a verification link to that '
            'address. Open it, then tap Continue.',
        ),
        if (state.error != null || state.info != null) ...[
          const SizedBox(height: 16),
          Text(
            state.error ?? state.info!,
            key: const ValueKey('activation-error'),
            style: TextStyle(color: state.error != null ? palette.danger : palette.textMuted, fontSize: 14, height: 1.35),
          ),
        ],
        const SizedBox(height: 24),
        BasicAppButton(
          onPressed: state.submitting ? () {} : () => context.read<ActivateAdminKeyCubit>().continueAfterVerification(),
          content: state.submitting
            ? SizedBox(
                height: 22,
                width: 22,
                child: CircularProgressIndicator(strokeWidth: 2.5, color: palette.onPrimary),
              )
            : Text(
                'Continue',
                style: TextStyle(color: palette.onPrimary, fontWeight: FontWeight.w500, fontSize: 16),
              ),
        ),
        const SizedBox(height: 8),
        TextButton(
          onPressed: state.submitting ? null : () => context.read<ActivateAdminKeyCubit>().resendVerificationEmail(),
          child: const Text('Resend email'),
        ),
        TextButton(
          onPressed: state.submitting ? null : () => context.read<ActivateAdminKeyCubit>().cancelVerification(),
          child: const Text('Cancel'),
        ),
      ],
    );
  }

  Widget _form(BuildContext context, ActivateAdminKeyState state) {
    var palette = context.palette;
    return AutofillGroup(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const AuthHeader(
            title: 'Activate admin access',
            subtitle: 'Enter the admin key from your platform provider. If you already have an '
              'account in this store, use its email and password.',
          ),
          const SizedBox(height: 28),
          _field(
            context,
            controller: _keyCon,
            hint: 'Admin key, e.g. BBL7-K9Q2-MXD4-TPRA',
            icon: Icons.key_rounded,
            fieldKey: const ValueKey('admin-key-field'),
            capitalization: TextCapitalization.characters,
            formatters: [
              FilteringTextInputFormatter.allow(RegExp(r'[A-Za-z0-9\- ]')),
              LengthLimitingTextInputFormatter(24),
              const _UpperCaseFormatter(),
            ],
          ),
          const SizedBox(height: 16),
          _field(
            context,
            controller: _nameCon,
            hint: 'Your name',
            icon: Icons.person_outline_rounded,
            fieldKey: const ValueKey('admin-name-field'),
            capitalization: TextCapitalization.words,
            autofill: const [AutofillHints.name],
          ),
          const SizedBox(height: 16),
          _field(
            context,
            controller: _emailCon,
            hint: 'Email',
            icon: Icons.mail_outline_rounded,
            fieldKey: const ValueKey('admin-email-field'),
            keyboard: TextInputType.emailAddress,
            autofill: const [AutofillHints.email],
          ),
          const SizedBox(height: 16),
          _field(
            context,
            controller: _passwordCon,
            hint: 'Password (at least 6 characters)',
            icon: Icons.lock_outline_rounded,
            fieldKey: const ValueKey('admin-password-field'),
            obscure: true,
            autofill: const [AutofillHints.password],
          ),
          if (state.error != null) ...[
            const SizedBox(height: 16),
            Text(
              state.error!,
              key: const ValueKey('activation-error'),
              style: TextStyle(color: palette.danger, fontSize: 14, height: 1.35),
            ),
          ],
          const SizedBox(height: 24),
          BasicAppButton(
            onPressed: state.submitting ? () {} : () => _submit(context),
            content: state.submitting
              ? SizedBox(
                  height: 22,
                  width: 22,
                  child: CircularProgressIndicator(strokeWidth: 2.5, color: palette.onPrimary),
                )
              : Text(
                  'Activate',
                  style: TextStyle(color: palette.onPrimary, fontWeight: FontWeight.w500, fontSize: 16),
                ),
          ),
        ],
      ),
    );
  }

  void _submit(BuildContext context) {
    FocusScope.of(context).unfocus();
    context.read<ActivateAdminKeyCubit>().submit(AdminKeyActivationReq(
      key: _keyCon.text,
      name: _nameCon.text,
      email: _emailCon.text,
      password: _passwordCon.text,
    ));
  }

  Widget _field(
    BuildContext context, {
    required TextEditingController controller,
    required String hint,
    required IconData icon,
    required Key fieldKey,
    TextInputType ? keyboard,
    TextCapitalization capitalization = TextCapitalization.none,
    List<TextInputFormatter> ? formatters,
    List<String> ? autofill,
    bool obscure = false,
  }) {
    return TextField(
      key: fieldKey,
      controller: controller,
      keyboardType: keyboard,
      textCapitalization: capitalization,
      inputFormatters: formatters,
      autofillHints: autofill,
      obscureText: obscure,
      enableSuggestions: !obscure,
      autocorrect: false,
      decoration: InputDecoration(
        hintText: hint,
        prefixIcon: Icon(icon, color: context.palette.iconMuted),
      ),
    );
  }
}

/// Shows the key in capitals as it is typed (keys are upper case).
class _UpperCaseFormatter extends TextInputFormatter {
  const _UpperCaseFormatter();

  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) {
    return newValue.copyWith(text: newValue.text.toUpperCase());
  }
}
