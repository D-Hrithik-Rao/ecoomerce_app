import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../common/bloc/branding/branding_cubit.dart';
import '../../../../domain/business/entities/store_settings.dart';
import '../../widgets/admin_cards.dart';
import '../../widgets/admin_feedback.dart';
import '../../widgets/admin_form_theme.dart';
import '../../widgets/admin_states.dart';
import '../bloc/admin_settings_cubits.dart';
import 'settings_form.dart';

/// Settings → Store: the shipping fee shoppers pay (replaces the old flat
/// ₹99), optional free shipping, and the store's contact details.
class StoreSettingsTab extends StatelessWidget {
  const StoreSettingsTab({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<StoreSettingsCubit, SettingsSectionState<StoreSettingsEntity>>(
      builder: (context, state) {
        if (state.loading) return const AdminLoadingView(message: 'Loading store settings…');
        if (state.data == null) {
          return AdminErrorView(
            message: state.error ?? 'Could not load the store settings.',
            onRetry: () => context.read<StoreSettingsCubit>().load(),
          );
        }
        return _StoreSettingsForm(settings: state.data!, saving: state.saving);
      },
    );
  }
}

class _StoreSettingsForm extends StatefulWidget {
  final StoreSettingsEntity settings;
  final bool saving;

  const _StoreSettingsForm({required this.settings, required this.saving});

  @override
  State<_StoreSettingsForm> createState() => _StoreSettingsFormState();
}

class _StoreSettingsFormState extends State<_StoreSettingsForm> {
  late final _fee = TextEditingController(text: SettingsAmounts.format(widget.settings.shippingFee));
  late final _freeAbove = TextEditingController(text: SettingsAmounts.format(widget.settings.freeShippingAbove));
  late final _email = TextEditingController(text: widget.settings.contactEmail);
  late final _phone = TextEditingController(text: widget.settings.contactPhone);
  String ? _feeError;
  String ? _freeAboveError;

  @override
  void dispose() {
    _fee.dispose();
    _freeAbove.dispose();
    _email.dispose();
    _phone.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    double ? fee;
    double ? freeAbove;
    String ? feeError;
    String ? freeAboveError;
    try {
      fee = SettingsAmounts.parse(_fee.text);
      if (fee == null) feeError = 'Enter the shipping fee (0 for free shipping).';
    } on FormatException {
      feeError = 'Enter an amount in rupees, e.g. 99.';
    }
    try {
      freeAbove = SettingsAmounts.parse(_freeAbove.text);
    } on FormatException {
      freeAboveError = 'Enter an amount in rupees, or leave it empty.';
    }
    setState(() {
      _feeError = feeError;
      _freeAboveError = freeAboveError;
    });
    if (feeError != null || freeAboveError != null) return;

    var error = await context.read<StoreSettingsCubit>().save(StoreSettingsEntity(
      shippingFee: fee!,
      freeShippingAbove: freeAbove,
      contactEmail: _email.text.trim(),
      contactPhone: _phone.text.trim(),
    ));
    if (!mounted) return;
    // About shows the store contact from the app's branding: refresh it.
    if (error == null) BrandingCubit.maybeOf(context)?.load();
    showAdminMessage(context, error ?? 'Store settings saved.', isError: error != null);
  }

  @override
  Widget build(BuildContext context) {
    return AdminFormTheme(
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
        children: [
          AdminSection(
            title: 'Shipping',
            child: Column(
              children: [
                SettingsField(
                  fieldKey: const ValueKey('shipping-fee-field'),
                  controller: _fee,
                  label: 'Shipping fee',
                  helper: 'Added to every order at checkout.',
                  error: _feeError,
                  amount: true,
                ),
                const SizedBox(height: 16),
                SettingsField(
                  fieldKey: const ValueKey('free-shipping-field'),
                  controller: _freeAbove,
                  label: 'Free shipping from (optional)',
                  helper: 'Orders whose items add up to this amount ship free. Leave empty for no free shipping.',
                  error: _freeAboveError,
                  amount: true,
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          AdminSection(
            title: 'Contact',
            child: Column(
              children: [
                SettingsField(
                  fieldKey: const ValueKey('contact-email-field'),
                  controller: _email,
                  label: 'Contact email',
                  keyboard: TextInputType.emailAddress,
                ),
                const SizedBox(height: 16),
                SettingsField(
                  fieldKey: const ValueKey('contact-phone-field'),
                  controller: _phone,
                  label: 'Contact phone',
                  keyboard: TextInputType.phone,
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          Align(
            alignment: Alignment.centerRight,
            child: FilledButton.icon(
              onPressed: widget.saving ? null : _save,
              icon: widget.saving
                ? const SizedBox(height: 16, width: 16, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.save_outlined),
              label: const Text('Save store settings'),
            ),
          ),
        ],
      ),
    );
  }
}
