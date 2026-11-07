import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/configs/theme/theme_extensions.dart';
import '../../../../domain/business/entities/integration.dart';
import '../../../../domain/order/order_fees.dart';
import '../../widgets/admin_cards.dart';
import '../../widgets/admin_feedback.dart';
import '../../widgets/admin_form_theme.dart';
import '../../widgets/admin_states.dart';
import '../../widgets/status_chips.dart';
import '../bloc/admin_settings_cubits.dart';
import 'settings_form.dart';

/// Settings → Payments & Shipping: the providers the platform allows for
/// this store (others are hidden), each with an on/off switch; cash on
/// delivery also has an extra charge and an order limit. Announced
/// providers show as "Coming soon".
class PaymentsTab extends StatelessWidget {
  const PaymentsTab({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<IntegrationsCubit, SettingsSectionState<List<IntegrationEntity>>>(
      builder: (context, state) {
        if (state.loading) return const AdminLoadingView(message: 'Loading payment and shipping options…');
        var list = state.data;
        if (list == null) {
          return AdminErrorView(
            message: state.error ?? 'Could not load the payment and shipping options.',
            onRetry: () => context.read<IntegrationsCubit>().load(),
          );
        }
        var usable = list.where((i) => i.available && i.allowed).toList();
        var comingSoon = list.where((i) => !i.available).toList();
        return AdminFormTheme(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
            children: [
              if (usable.isEmpty)
                const AdminEmptyView(
                  icon: Icons.payments_outlined,
                  title: 'No payment options yet',
                  message: 'Your platform provider has not enabled a payment or shipping option for this store. '
                    'Until one is on, shoppers see "This store is not accepting orders right now".',
                ),
              for (var integration in usable) ...[
                integration.isCod
                  ? _CodCard(integration: integration, saving: state.saving)
                  : _ProviderCard(integration: integration, saving: state.saving),
                const SizedBox(height: 16),
              ],
              for (var integration in comingSoon) ...[
                _ComingSoonCard(integration: integration),
                const SizedBox(height: 12),
              ],
            ],
          ),
        );
      },
    );
  }
}

Future<void> _save(BuildContext context, IntegrationEntity integration, String success) async {
  var error = await context.read<IntegrationsCubit>().save(integration);
  if (!context.mounted) return;
  showAdminMessage(context, error ?? success, isError: error != null);
}

class _ProviderCard extends StatelessWidget {
  final IntegrationEntity integration;
  final bool saving;

  const _ProviderCard({required this.integration, required this.saving});

  @override
  Widget build(BuildContext context) {
    return AdminSection(
      title: integration.name,
      trailing: Switch(
        value: integration.enabled,
        onChanged: saving
          ? null
          : (on) => _save(context, integration.copyWith(enabled: on), '${integration.name} is ${on ? 'on' : 'off'}.'),
      ),
      child: Text(
        integration.description.isEmpty ? 'Switch it on to offer it to shoppers.' : integration.description,
        style: TextStyle(color: context.palette.textMuted),
      ),
    );
  }
}

class _CodCard extends StatefulWidget {
  final IntegrationEntity integration;
  final bool saving;

  const _CodCard({required this.integration, required this.saving});

  @override
  State<_CodCard> createState() => _CodCardState();
}

class _CodCardState extends State<_CodCard> {
  late final _charge = TextEditingController(text: SettingsAmounts.format(widget.integration.cod.extraCharge));
  late final _limit = TextEditingController(text: SettingsAmounts.format(widget.integration.cod.maxOrderValue));
  String ? _chargeError;
  String ? _limitError;

  @override
  void dispose() {
    _charge.dispose();
    _limit.dispose();
    super.dispose();
  }

  /// The settings in the fields, or null (with the errors shown) when they
  /// are not valid.
  CodSettings ? _settings() {
    double ? charge;
    double ? limit;
    String ? chargeError;
    String ? limitError;
    try {
      charge = SettingsAmounts.parse(_charge.text) ?? 0;
      // Checked here: the saved map is re-read through CodSettings.fromMap,
      // which turns an out-of-range charge into 0.
      if (charge > OrderFees.maxFee) chargeError = 'The COD charge can be at most ₹1,00,000.';
    } on FormatException {
      chargeError = 'Enter an amount in rupees, or 0.';
    }
    try {
      limit = SettingsAmounts.parse(_limit.text);
      if (limit != null && limit <= 0) limitError = 'Enter more than ₹0, or leave it empty for no limit.';
      if (limit != null && limit > 10000000) limitError = 'The COD limit can be at most ₹1,00,00,000.';
    } on FormatException {
      limitError = 'Enter an amount in rupees, or leave it empty.';
    }
    setState(() {
      _chargeError = chargeError;
      _limitError = limitError;
    });
    if (chargeError != null || limitError != null) return null;
    return CodSettings(extraCharge: charge ?? 0, maxOrderValue: limit);
  }

  void _switch(bool on) {
    var settings = _settings();
    if (settings == null) return;
    _save(context, widget.integration.copyWith(enabled: on, settings: settings.toMap()),
      on ? 'Cash on Delivery is on.' : 'Cash on Delivery is off. Shoppers cannot place orders.');
  }

  void _saveSettings() {
    var settings = _settings();
    if (settings == null) return;
    _save(context, widget.integration.copyWith(settings: settings.toMap()), 'Cash on Delivery settings saved.');
  }

  @override
  Widget build(BuildContext context) {
    var palette = context.palette;
    var integration = widget.integration;
    return AdminSection(
      title: integration.name,
      trailing: Switch(
        key: const ValueKey('cod-switch'),
        value: integration.enabled,
        onChanged: widget.saving ? null : _switch,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              StatusPill(
                label: integration.enabled ? 'On' : 'Off',
                color: integration.enabled ? palette.success : palette.textMuted,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  integration.enabled
                    ? 'Shoppers pay when the order arrives.'
                    : 'Shoppers cannot place orders while it is off.',
                  style: TextStyle(color: palette.textMuted, fontSize: 13),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          SettingsField(
            fieldKey: const ValueKey('cod-charge-field'),
            controller: _charge,
            label: 'Extra COD charge',
            helper: 'Added to cash-on-delivery orders. 0 for none.',
            error: _chargeError,
            amount: true,
          ),
          const SizedBox(height: 16),
          SettingsField(
            fieldKey: const ValueKey('cod-limit-field'),
            controller: _limit,
            label: 'Maximum order value (optional)',
            helper: 'Orders whose items add up to more than this cannot use COD. Leave empty for no limit.',
            error: _limitError,
            amount: true,
          ),
          const SizedBox(height: 16),
          Align(
            alignment: Alignment.centerRight,
            child: FilledButton.icon(
              onPressed: widget.saving ? null : _saveSettings,
              icon: const Icon(Icons.save_outlined),
              label: const Text('Save COD settings'),
            ),
          ),
        ],
      ),
    );
  }
}

class _ComingSoonCard extends StatelessWidget {
  final IntegrationEntity integration;

  const _ComingSoonCard({required this.integration});

  @override
  Widget build(BuildContext context) {
    var palette = context.palette;
    return AdminSection(
      title: integration.name,
      trailing: StatusPill(label: 'Coming soon', color: palette.info),
      child: Text(
        integration.description.isEmpty ? 'Not available yet.' : integration.description,
        style: TextStyle(color: palette.textMuted),
      ),
    );
  }
}
