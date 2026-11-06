import 'dart:async';

import 'package:babli_fashion/core/configs/theme/theme_extensions.dart';
import 'package:babli_fashion/core/di/locator.dart';
import 'package:babli_fashion/domain/super_admin/entities/business.dart';
import 'package:babli_fashion/domain/super_admin/entities/records.dart';
import 'package:babli_fashion/domain/super_admin/logic/business_rules.dart';
import 'package:babli_fashion/domain/super_admin/logic/share_links.dart';
import 'package:babli_fashion/domain/super_admin/repository/super_admin_repository.dart';
import 'package:babli_fashion/presentation/admin/helpers/admin_format.dart';
import 'package:babli_fashion/presentation/admin/widgets/admin_cards.dart';
import 'package:babli_fashion/presentation/admin/widgets/admin_data_table.dart';
import 'package:babli_fashion/presentation/admin/widgets/admin_feedback.dart';
import 'package:babli_fashion/presentation/admin/widgets/admin_form_theme.dart';
import 'package:babli_fashion/presentation/admin/widgets/admin_notice.dart';
import 'package:babli_fashion/presentation/admin/widgets/copyable_value.dart';
import 'package:babli_fashion/presentation/admin/widgets/status_chips.dart';
import 'package:flutter/material.dart';

import '../../widgets/sa_ui.dart';

/// Generate licence keys (shown once), revoke unused keys, remove admins.
class AdminsKeysTab extends StatefulWidget {
  final BusinessRecord business;
  const AdminsKeysTab({required this.business, super.key});

  @override
  State<AdminsKeysTab> createState() => _AdminsKeysTabState();
}

class _AdminsKeysTabState extends State<AdminsKeysTab> {
  final _repo = sl<SuperAdminRepository>();
  final _label = TextEditingController();
  final _email = TextEditingController();
  final _formKey = GlobalKey<FormState>();
  late final Stream<List<AdminKeyRecord>> _keys = _repo.watchKeys(widget.business.id);
  late final Stream<List<BusinessAdminRecord>> _admins = _repo.watchAdmins(widget.business.id);
  bool _generating = false;
  PlatformBranding _branding = const PlatformBranding();
  StreamSubscription<PlatformBranding> ? _brandingSub;

  String get _bid => widget.business.id;

  @override
  void initState() {
    super.initState();
    // Platform name for the share message (default name if unreadable).
    _brandingSub = _repo.watchBranding().listen((b) => _branding = b, onError: (_) {});
  }

  @override
  void dispose() {
    _brandingSub?.cancel();
    _label.dispose();
    _email.dispose();
    super.dispose();
  }

  Future<void> _generate() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _generating = true);
    GeneratedKey ? generated;
    await runSaAction(context, () async {
      generated = await _repo.generateKey(_bid, label: _label.text, boundEmail: _email.text);
    });
    if (!mounted) return;
    setState(() => _generating = false);
    if (generated == null) return;
    var boundEmail = _email.text.trim().toLowerCase();
    _label.clear();
    _email.clear();
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _KeyShownOnceDialog(
        generated: generated!,
        businessName: widget.business.name,
        boundEmail: boundEmail,
        platformName: _branding.platformName,
      ),
    );
  }

  Future<void> _revoke(AdminKeyRecord key) async {
    var confirmed = await showConfirmDialog(
      context,
      title: 'Revoke key ••••${key.last4}?',
      message: 'The key can no longer be used to activate an admin. This cannot be undone.',
      confirmLabel: 'Revoke',
      destructive: true,
    );
    if (!confirmed || !mounted) return;
    await runSaAction(context, () => _repo.revokeKey(_bid, key.id), success: 'Key revoked');
  }

  Future<void> _remove(BusinessAdminRecord admin) async {
    var confirmed = await showConfirmDialog(
      context,
      title: 'Remove admin?',
      message: '${admin.email.isEmpty ? admin.uid : admin.email} loses admin access to ${widget.business.name} immediately. '
        'Their shopper account stays. To make them an admin again, generate a new key.',
      confirmLabel: 'Remove admin',
      destructive: true,
    );
    if (!confirmed || !mounted) return;
    await runSaAction(context, () => _repo.removeAdmin(_bid, admin.uid), success: 'Admin removed');
  }

  @override
  Widget build(BuildContext context) {
    var palette = context.palette;
    var now = DateTime.now();
    return SaPageBody(
      children: [
        AdminSection(
          title: 'Generate a licence key',
          child: AdminFormTheme(
            child: Form(
              key: _formKey,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const SaHint('One key per admin. It works once, expires if unused (see Settings > Defaults) and is shown '
                    'only once. If it is lost, revoke it and generate a new one.'),
                  if (widget.business.isLocked) ...[
                    const SizedBox(height: 8),
                    AdminNotice(
                      message: 'This business is locked; a key cannot be activated until it is unlocked.',
                      icon: Icons.lock_outline_rounded,
                      color: palette.warning,
                    ),
                  ],
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 12,
                    runSpacing: 12,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      SizedBox(
                        width: 260,
                        child: TextFormField(
                          key: const ValueKey('key-label'),
                          controller: _label,
                          decoration: const InputDecoration(labelText: 'Label (optional)', hintText: 'e.g. Owner'),
                          validator: (v) => BusinessRules.maxLength(v, 100),
                        ),
                      ),
                      SizedBox(
                        width: 300,
                        child: TextFormField(
                          key: const ValueKey('key-email'),
                          controller: _email,
                          keyboardType: TextInputType.emailAddress,
                          decoration: const InputDecoration(labelText: 'Only for this email (optional)'),
                          validator: BusinessRules.optionalEmail,
                        ),
                      ),
                      FilledButton.icon(
                        key: const ValueKey('generate-key'),
                        onPressed: _generating ? null : _generate,
                        icon: const Icon(Icons.key_rounded),
                        label: const Text('Generate key'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: 12),
        AdminSection(
          title: 'Keys',
          child: StreamView<List<AdminKeyRecord>>(
            stream: _keys,
            compact: true,
            builder: (context, keys) {
              if (keys.isEmpty) return Text('No keys yet.', style: TextStyle(color: palette.textMuted));
              return AdminResponsiveTable<AdminKeyRecord>(
                rows: keys,
                columns: [
                  AdminDataColumn(label: 'Key', cell: (context, k) => Text('••••-${k.last4}')),
                  AdminDataColumn(label: 'Label', cell: (context, k) => Text(k.label.isEmpty ? '—' : k.label)),
                  AdminDataColumn(label: 'Only for', cell: (context, k) => Text(k.boundEmail.isEmpty ? 'Anyone' : k.boundEmail)),
                  AdminDataColumn(label: 'Status', cell: (context, k) => KeyStatusPill(status: k.displayStatus(now))),
                  AdminDataColumn(label: 'Expires', cell: (context, k) => Text(AdminFormat.date(k.expiresAt))),
                  AdminDataColumn(label: 'Used', cell: (context, k) => Text(k.usedAt == null ? '—' : AdminFormat.dateTime(k.usedAt))),
                  AdminDataColumn(label: '', cell: (context, k) => _revokeButton(k, now)),
                ],
                cardBuilder: (context, k) => Card(
                  child: ListTile(
                    title: Text('••••-${k.last4}${k.label.isEmpty ? '' : '  ·  ${k.label}'}'),
                    subtitle: Text([
                      k.boundEmail.isEmpty ? 'Anyone' : k.boundEmail,
                      'Expires ${AdminFormat.date(k.expiresAt)}',
                      if (k.usedAt != null) 'Used ${AdminFormat.dateTime(k.usedAt)}',
                    ].join(' · ')),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [KeyStatusPill(status: k.displayStatus(now)), _revokeButton(k, now)],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 12),
        AdminSection(
          title: 'Admins',
          child: StreamView<List<BusinessAdminRecord>>(
            stream: _admins,
            compact: true,
            builder: (context, admins) {
              if (admins.isEmpty) {
                return Text('No admin has activated a key yet.', style: TextStyle(color: palette.textMuted));
              }
              return AdminResponsiveTable<BusinessAdminRecord>(
                rows: admins,
                columns: [
                  AdminDataColumn(label: 'Name', cell: (context, a) => Text(a.name.isEmpty ? '—' : a.name)),
                  AdminDataColumn(label: 'Email', cell: (context, a) => Text(a.email)),
                  AdminDataColumn(
                    label: 'Status',
                    cell: (context, a) => StatusPill(
                      label: a.isActive ? 'Active' : 'Removed',
                      color: a.isActive ? palette.success : palette.textMuted,
                    ),
                  ),
                  AdminDataColumn(label: 'Activated', cell: (context, a) => Text(AdminFormat.dateTime(a.activatedAt))),
                  AdminDataColumn(label: '', cell: (context, a) => _removeButton(a)),
                ],
                cardBuilder: (context, a) => Card(
                  child: ListTile(
                    title: Text(a.name.isEmpty ? a.email : a.name),
                    subtitle: Text('${a.email} · ${a.isActive ? 'Active' : 'Removed'} · since ${AdminFormat.date(a.activatedAt)}'),
                    trailing: _removeButton(a),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _revokeButton(AdminKeyRecord key, DateTime now) {
    if (!key.canRevoke(now)) return const SizedBox.shrink();
    return TextButton(onPressed: () => _revoke(key), child: const Text('Revoke'));
  }

  Widget _removeButton(BusinessAdminRecord admin) {
    if (!admin.isActive) return const SizedBox.shrink();
    return TextButton(
      onPressed: () => _remove(admin),
      style: TextButton.styleFrom(foregroundColor: context.palette.danger),
      child: const Text('Remove'),
    );
  }
}

/// Shows the new key once, with Copy, email and WhatsApp sharing.
class _KeyShownOnceDialog extends StatelessWidget {
  final GeneratedKey generated;
  final String businessName;
  final String boundEmail;
  final String platformName;

  const _KeyShownOnceDialog({
    required this.generated,
    required this.businessName,
    required this.boundEmail,
    required this.platformName,
  });

  @override
  Widget build(BuildContext context) {
    var palette = context.palette;
    var message = ShareLinks.keyMessage(
      businessName: businessName,
      key: generated.key,
      expiresAt: generated.expiresAt,
      platformName: platformName,
      boundEmail: boundEmail,
    );
    return AlertDialog(
      title: const Text('Licence key generated'),
      content: SizedBox(
        width: 460,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AdminNotice(
              title: 'Shown only once',
              message: 'Copy or share the key now. Only its last 4 characters are stored, so it cannot be shown again.',
              icon: Icons.visibility_off_outlined,
              color: palette.warning,
            ),
            const SizedBox(height: 16),
            CopyableValue(key: const ValueKey('generated-key'), value: generated.key, large: true, copiedMessage: 'Key copied'),
            const SizedBox(height: 8),
            Text(
              'Expires ${AdminFormat.date(generated.expiresAt)}${boundEmail.isEmpty ? '' : ' · only for $boundEmail'}',
              style: TextStyle(color: palette.textMuted, fontSize: 13),
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                OutlinedButton.icon(
                  onPressed: () => unawaited(openExternal(context, ShareLinks.email(
                    to: boundEmail,
                    subject: 'Your admin licence key for $businessName',
                    body: message,
                  ))),
                  icon: const Icon(Icons.mail_outline_rounded),
                  label: const Text('Share by email'),
                ),
                OutlinedButton.icon(
                  onPressed: () => unawaited(openExternal(context, ShareLinks.whatsApp(text: message))),
                  icon: const Icon(Icons.chat_outlined),
                  label: const Text('Share on WhatsApp'),
                ),
              ],
            ),
          ],
        ),
      ),
      actions: [
        FilledButton(
          key: const ValueKey('key-dialog-done'),
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Done, I saved it'),
        ),
      ],
    );
  }
}
