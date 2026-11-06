import 'package:babli_fashion/core/configs/theme/theme_extensions.dart';
import 'package:babli_fashion/core/di/locator.dart';
import 'package:babli_fashion/domain/super_admin/entities/business.dart';
import 'package:babli_fashion/domain/super_admin/entities/records.dart';
import 'package:babli_fashion/domain/super_admin/logic/business_rules.dart';
import 'package:babli_fashion/domain/super_admin/repository/super_admin_repository.dart';
import 'package:babli_fashion/presentation/admin/widgets/admin_cards.dart';
import 'package:babli_fashion/presentation/admin/widgets/admin_form_theme.dart';
import 'package:babli_fashion/presentation/admin/widgets/admin_notice.dart';
import 'package:babli_fashion/presentation/admin/widgets/status_chips.dart';
import 'package:flutter/material.dart';

import '../../widgets/sa_ui.dart';

/// Which providers the business may use (and who enters their keys), plus
/// the shipping fee.
class IntegrationsTab extends StatefulWidget {
  final BusinessRecord business;
  const IntegrationsTab({required this.business, super.key});

  @override
  State<IntegrationsTab> createState() => _IntegrationsTabState();
}

class _IntegrationsTabState extends State<IntegrationsTab> {
  final _repo = sl<SuperAdminRepository>();
  late final Stream<List<CatalogEntry>> _catalog = _repo.watchCatalog();
  late final Stream<List<IntegrationRecord>> _integrations = _repo.watchIntegrations(widget.business.id);
  late final Stream<StoreSettingsRecord?> _settings = _repo.watchStoreSettings(widget.business.id);

  String get _bid => widget.business.id;

  Future<void> _setAccess(CatalogEntry entry, IntegrationRecord current, {bool ? allowed, String ? keysManagedBy}) {
    return runSaAction(
      context,
      () => _repo.setIntegrationAccess(
        _bid,
        entry.id,
        allowed: allowed ?? current.allowed,
        keysManagedBy: keysManagedBy ?? current.keysManagedBy,
      ),
      success: allowed == null ? 'Saved' : (allowed ? '${entry.name} allowed' : '${entry.name} blocked and switched off'),
    );
  }

  @override
  Widget build(BuildContext context) {
    var palette = context.palette;
    return SaPageBody(
      maxWidth: 960,
      children: [
        AdminSection(
          title: 'Payment and shipping providers',
          child: StreamView<List<CatalogEntry>>(
            stream: _catalog,
            compact: true,
            builder: (context, catalog) {
              if (catalog.isEmpty) {
                return AdminNotice(
                  title: 'Provider catalog is empty',
                  message: 'IntegrationCatalog has no providers yet (tool/admin seed writes them). '
                    'Add the v1 catalog: Cash on Delivery (available) and Razorpay, Shiprocket, Unicommerce (coming soon).',
                  icon: Icons.inventory_2_outlined,
                  action: TextButton(
                    key: const ValueKey('seed-catalog'),
                    onPressed: () => runSaAction(context, _repo.seedCatalog, success: 'Catalog added'),
                    child: const Text('Add provider catalog'),
                  ),
                );
              }
              return StreamView<List<IntegrationRecord>>(
                stream: _integrations,
                compact: true,
                builder: (context, integrations) => Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const SaHint('Allowing a provider lets the business admin switch it on in their Settings. '
                      'Blocking it also switches it off. Only Cash on Delivery is available in v1.'),
                    const SizedBox(height: 8),
                    for (var entry in catalog)
                      _ProviderTile(
                        entry: entry,
                        current: integrations.firstWhere(
                          (i) => i.providerId == entry.id,
                          orElse: () => IntegrationRecord(providerId: entry.id),
                        ),
                        onAllowed: (current, v) => _setAccess(entry, current, allowed: v),
                        onKeysManagedBy: (current, v) => _setAccess(entry, current, keysManagedBy: v),
                      ),
                  ],
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 12),
        AdminSection(
          title: 'Shipping fee',
          child: StreamView<StoreSettingsRecord?>(
            stream: _settings,
            compact: true,
            builder: (context, settings) => _ShippingForm(
              key: ValueKey(settings == null ? 'none' : '${settings.shippingFee}-${settings.freeShippingAbove}'),
              settings: settings ?? const StoreSettingsRecord(),
              missing: settings == null,
              onSave: (s) => runSaAction(context, () => _repo.saveStoreSettings(_bid, s), success: 'Shipping saved'),
            ),
          ),
        ),
        if (widget.business.isLocked) ...[
          const SizedBox(height: 12),
          AdminNotice(
            message: 'The business is locked: its admins cannot change these settings until it is unlocked.',
            icon: Icons.lock_outline_rounded,
            color: palette.warning,
          ),
        ],
      ],
    );
  }
}

class _ProviderTile extends StatelessWidget {
  final CatalogEntry entry;
  final IntegrationRecord current;
  final void Function(IntegrationRecord current, bool allowed) onAllowed;
  final void Function(IntegrationRecord current, String keysManagedBy) onKeysManagedBy;

  const _ProviderTile({
    required this.entry,
    required this.current,
    required this.onAllowed,
    required this.onKeysManagedBy,
  });

  @override
  Widget build(BuildContext context) {
    var palette = context.palette;
    var available = entry.isAvailable;
    var category = {'payment': 'Payment', 'shipping': 'Shipping', 'oms': 'Order management'}[entry.category] ?? entry.category;
    return Opacity(
      opacity: available ? 1 : 0.55,
      child: Container(
        margin: const EdgeInsets.only(top: 8),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: palette.border),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(entry.name, style: TextStyle(color: palette.textPrimary, fontWeight: FontWeight.w700, fontSize: 15)),
                      Text('$category${entry.description.isEmpty ? '' : ' · ${entry.description}'}',
                        style: TextStyle(color: palette.textMuted, fontSize: 13)),
                    ],
                  ),
                ),
                if (!available)
                  StatusPill(label: 'Coming soon', color: palette.textMuted)
                else
                  Switch(
                    key: ValueKey('allow-${entry.id}'),
                    value: current.allowed,
                    onChanged: (v) => onAllowed(current, v),
                  ),
              ],
            ),
            if (available) ...[
              const SizedBox(height: 8),
              Wrap(
                spacing: 12,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  StatusPill(
                    label: current.allowed ? 'Allowed' : 'Not allowed',
                    color: current.allowed ? palette.success : palette.textMuted,
                  ),
                  StatusPill(
                    label: current.enabled ? 'Switched on by admin' : 'Off',
                    color: current.enabled ? palette.success : palette.textMuted,
                  ),
                  DropdownButton<String>(
                    value: current.keysManagedBy == 'superAdmin' ? 'superAdmin' : 'admin',
                    underline: const SizedBox.shrink(),
                    items: const [
                      DropdownMenuItem(value: 'admin', child: Text('Keys managed by: business admin')),
                      DropdownMenuItem(value: 'superAdmin', child: Text('Keys managed by: Super Admin')),
                    ],
                    onChanged: (v) {
                      if (v != null && v != current.keysManagedBy) onKeysManagedBy(current, v);
                    },
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _ShippingForm extends StatefulWidget {
  final StoreSettingsRecord settings;
  final bool missing;
  final Future<bool> Function(StoreSettingsRecord settings) onSave;

  const _ShippingForm({required this.settings, required this.missing, required this.onSave, super.key});

  @override
  State<_ShippingForm> createState() => _ShippingFormState();
}

class _ShippingFormState extends State<_ShippingForm> {
  final _formKey = GlobalKey<FormState>();
  late final _fee = TextEditingController(text: _num(widget.settings.shippingFee));
  late final _free = TextEditingController(
    text: widget.settings.freeShippingAbove == null ? '' : _num(widget.settings.freeShippingAbove!),
  );
  bool _saving = false;

  static String _num(num n) => n == n.truncate() ? n.toInt().toString() : n.toString();

  @override
  void dispose() {
    _fee.dispose();
    _free.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AdminFormTheme(
      child: Form(
        key: _formKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (widget.missing) ...[
              const SaHint('This business has no store settings yet; saving creates them.'),
              const SizedBox(height: 8),
            ],
            Wrap(
              spacing: 12,
              runSpacing: 12,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                SizedBox(
                  width: 200,
                  child: TextFormField(
                    controller: _fee,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(labelText: 'Shipping fee (₹)'),
                    validator: (v) => BusinessRules.amount(v, max: 100000),
                  ),
                ),
                SizedBox(
                  width: 240,
                  child: TextFormField(
                    controller: _free,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(labelText: 'Free shipping above (₹)', hintText: 'Empty: never'),
                    validator: (v) => BusinessRules.amount(v, allowEmpty: true),
                  ),
                ),
                FilledButton(
                  onPressed: _saving
                    ? null
                    : () async {
                        if (!_formKey.currentState!.validate()) return;
                        setState(() => _saving = true);
                        await widget.onSave(StoreSettingsRecord(
                          shippingFee: num.parse(_fee.text.trim()),
                          freeShippingAbove: _free.text.trim().isEmpty ? null : num.parse(_free.text.trim()),
                          contactEmail: widget.settings.contactEmail,
                          contactPhone: widget.settings.contactPhone,
                        ));
                        if (mounted) setState(() => _saving = false);
                      },
                  child: const Text('Save shipping'),
                ),
              ],
            ),
            const SizedBox(height: 8),
            const SaHint('The business admin can also change these in their Settings.'),
          ],
        ),
      ),
    );
  }
}
