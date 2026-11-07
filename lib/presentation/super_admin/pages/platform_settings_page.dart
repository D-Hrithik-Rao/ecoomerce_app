import 'package:babli_fashion/core/di/locator.dart';
import 'package:babli_fashion/domain/super_admin/entities/records.dart';
import 'package:babli_fashion/domain/super_admin/logic/business_rules.dart';
import 'package:babli_fashion/domain/super_admin/repository/super_admin_repository.dart';
import 'package:babli_fashion/presentation/admin/widgets/admin_cards.dart';
import 'package:babli_fashion/presentation/admin/widgets/admin_feedback.dart';
import 'package:babli_fashion/presentation/admin/widgets/admin_form_theme.dart';
import 'package:babli_fashion/presentation/admin/widgets/admin_notice.dart';
import 'package:babli_fashion/presentation/admin/widgets/admin_states.dart';
import 'package:flutter/material.dart';

import '../widgets/sa_shell.dart';
import '../widgets/sa_ui.dart';

/// PlatformSettings/branding (public: shown in every app's footer) and
/// PlatformSettings/defaults.
class PlatformSettingsPage extends StatefulWidget {
  const PlatformSettingsPage({super.key});

  @override
  State<PlatformSettingsPage> createState() => _PlatformSettingsPageState();
}

class _PlatformSettingsPageState extends State<PlatformSettingsPage> {
  final _repo = sl<SuperAdminRepository>();
  late Future<(PlatformBranding, PlatformDefaults)> _load = _fetch();

  Future<(PlatformBranding, PlatformDefaults)> _fetch() async {
    var branding = await _repo.getBranding();
    var defaults = await _repo.getDefaults();
    return (branding, defaults);
  }

  @override
  Widget build(BuildContext context) {
    return SaPage(
      title: 'Platform settings',
      body: FutureBuilder<(PlatformBranding, PlatformDefaults)>(
        future: _load,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return AdminErrorView(
              message: describeSaError(snapshot.error!),
              onRetry: () => setState(() => _load = _fetch()),
            );
          }
          if (!snapshot.hasData) return const AdminLoadingView();
          var (branding, defaults) = snapshot.data!;
          return SaPageBody(
            maxWidth: 900,
            children: [
              _BrandingForm(initial: branding, onSave: (b) => runSaAction(context, () => _repo.saveBranding(b), success: 'Branding saved')),
              const SizedBox(height: 12),
              _DefaultsForm(initial: defaults, onSave: (d) => runSaAction(context, () => _repo.saveDefaults(d), success: 'Defaults saved')),
              const SizedBox(height: 12),
              const AdminSection(
                title: 'AMC payment links',
                child: AdminNotice(
                  message: 'Razorpay payment links are created in your Razorpay dashboard (Payment Links, available on the '
                    'free plan) and pasted into an AMC period. No Razorpay keys are stored in the apps; automatic links '
                    'and payment confirmation need the paid Firebase plan (Cloud Functions).',
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _BrandingForm extends StatefulWidget {
  final PlatformBranding initial;
  final Future<bool> Function(PlatformBranding branding) onSave;

  const _BrandingForm({required this.initial, required this.onSave});

  @override
  State<_BrandingForm> createState() => _BrandingFormState();
}

class _BrandingFormState extends State<_BrandingForm> {
  final _formKey = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.initial.platformName);
  late final _logo = TextEditingController(text: widget.initial.logoUrl);
  late final _copyright = TextEditingController(text: widget.initial.copyrightText);
  late final _powered = TextEditingController(text: widget.initial.poweredByText);
  late final _email = TextEditingController(text: widget.initial.supportEmail);
  late final _phone = TextEditingController(text: widget.initial.supportPhone);
  late final _terms = TextEditingController(text: widget.initial.termsUrl);
  late final _privacy = TextEditingController(text: widget.initial.privacyUrl);
  bool _saving = false;

  List<TextEditingController> get _all => [_name, _logo, _copyright, _powered, _email, _phone, _terms, _privacy];

  @override
  void dispose() {
    for (var c in _all) {
      c.dispose();
    }
    super.dispose();
  }

  PlatformBranding get _value => PlatformBranding(
    platformName: _name.text.trim(),
    logoUrl: _logo.text.trim(),
    copyrightText: _copyright.text.trim(),
    poweredByText: _powered.text.trim(),
    supportEmail: _email.text.trim(),
    supportPhone: _phone.text.trim(),
    termsUrl: _terms.text.trim(),
    privacyUrl: _privacy.text.trim(),
  );

  @override
  Widget build(BuildContext context) {
    Widget field(TextEditingController c, String label, String ? Function(String ?) validator, {String ? helper, Key ? key}) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: TextFormField(
          key: key,
          controller: c,
          decoration: InputDecoration(labelText: label, helperText: helper),
          validator: validator,
          onChanged: (_) => setState(() {}),
        ),
      );
    }

    return AdminSection(
      title: 'Branding',
      child: AdminFormTheme(
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SaHint('Public: every store app shows the footer on the splash, login and About screens.'),
              const SizedBox(height: 12),
              field(_name, 'Platform name', (v) => BusinessRules.requiredText(v, 'platform name'), key: const ValueKey('platform-name')),
              field(_logo, 'Logo URL (https)', BusinessRules.optionalHttpsUrl),
              field(_copyright, 'Copyright text', (v) => BusinessRules.maxLength(v, 200),
                helper: 'e.g. "© 2026 Your Platform. All rights reserved."'),
              field(_powered, '"Powered by" line (optional)', (v) => BusinessRules.maxLength(v, 200),
                helper: 'Replaces "Powered by <platform name>" when set.'),
              field(_email, 'Support email', BusinessRules.optionalEmail),
              field(_phone, 'Support phone', BusinessRules.optionalPhone),
              field(_terms, 'Terms URL (https)', BusinessRules.optionalHttpsUrl),
              field(_privacy, 'Privacy policy URL (https)', BusinessRules.optionalHttpsUrl),
              AdminInfoRow(label: 'Footer preview', value: _value.footer),
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerRight,
                child: FilledButton(
                  key: const ValueKey('save-branding'),
                  onPressed: _saving
                    ? null
                    : () async {
                        if (!_formKey.currentState!.validate()) return;
                        setState(() => _saving = true);
                        await widget.onSave(_value);
                        if (mounted) setState(() => _saving = false);
                      },
                  child: const Text('Save branding'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DefaultsForm extends StatefulWidget {
  final PlatformDefaults initial;
  final Future<bool> Function(PlatformDefaults defaults) onSave;

  const _DefaultsForm({required this.initial, required this.onSave});

  @override
  State<_DefaultsForm> createState() => _DefaultsFormState();
}

class _DefaultsFormState extends State<_DefaultsForm> {
  final _formKey = GlobalKey<FormState>();
  late final _days = TextEditingController(text: widget.initial.reminderDaysBefore.join(', '));
  late final _repeat = TextEditingController(text: '${widget.initial.reminderRepeatAfterDays}');
  late final _expiry = TextEditingController(text: '${widget.initial.keyExpiryDays}');
  late final _shipping = TextEditingController(
    text: widget.initial.defaultShippingFee == widget.initial.defaultShippingFee.truncate()
      ? '${widget.initial.defaultShippingFee.toInt()}'
      : '${widget.initial.defaultShippingFee}',
  );
  bool _saving = false;

  @override
  void dispose() {
    _days.dispose();
    _repeat.dispose();
    _expiry.dispose();
    _shipping.dispose();
    super.dispose();
  }

  static List<int> ? parseDays(String text) {
    var parts = text.split(RegExp(r'[,\s]+')).where((p) => p.isNotEmpty).toList();
    var days = <int>[];
    for (var p in parts) {
      var n = int.tryParse(p);
      if (n == null || n < 0 || n > 365) return null;
      days.add(n);
    }
    if (days.length > 10) return null;
    return days.toSet().toList()..sort((a, b) => b.compareTo(a));
  }

  static String ? _intRange(String ? v, int min, int max) {
    var n = int.tryParse((v ?? '').trim());
    if (n == null) return 'Enter a whole number';
    if (n < min || n > max) return 'Between $min and $max';
    return null;
  }

  @override
  Widget build(BuildContext context) {
    return AdminSection(
      title: 'Defaults',
      child: AdminFormTheme(
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextFormField(
                controller: _days,
                decoration: const InputDecoration(
                  labelText: 'Reminder days before AMC expiry',
                  helperText: 'Comma-separated, up to 10, e.g. 30, 15, 7, 1, 0. The largest is the "AMC expiring" window of the '
                    'dashboard and the businesses list; on these days the business is marked "Reminder due today" '
                    '(reminders are sent by hand on the free plan).',
                  helperMaxLines: 4,
                ),
                validator: (v) => parseDays(v ?? '') == null ? 'Whole numbers 0-365, at most 10' : null,
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _repeat,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Repeat reminders every (days) after expiry',
                  helperText: 'An expired AMC is marked "Reminder due today" the day after it ends and then every this many days.',
                  helperMaxLines: 3,
                ),
                validator: (v) => _intRange(v, 1, 365),
              ),
              const SizedBox(height: 12),
              TextFormField(
                key: const ValueKey('key-expiry-days'),
                controller: _expiry,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Licence keys expire after (days)'),
                validator: (v) => _intRange(v, 1, 365),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _shipping,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(labelText: 'Default shipping fee for new businesses (₹)'),
                validator: (v) => BusinessRules.amount(v, max: 100000),
              ),
              const SizedBox(height: 12),
              Align(
                alignment: Alignment.centerRight,
                child: FilledButton(
                  onPressed: _saving
                    ? null
                    : () async {
                        if (!_formKey.currentState!.validate()) {
                          showAdminMessage(context, 'Check the highlighted fields.', isError: true);
                          return;
                        }
                        setState(() => _saving = true);
                        await widget.onSave(PlatformDefaults(
                          reminderDaysBefore: parseDays(_days.text)!,
                          reminderRepeatAfterDays: int.parse(_repeat.text.trim()),
                          keyExpiryDays: int.parse(_expiry.text.trim()),
                          defaultShippingFee: num.parse(_shipping.text.trim()),
                        ));
                        if (mounted) setState(() => _saving = false);
                      },
                  child: const Text('Save defaults'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
