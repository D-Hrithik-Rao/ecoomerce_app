import 'package:babli_fashion/core/configs/theme/theme_extensions.dart';
import 'package:babli_fashion/core/di/locator.dart';
import 'package:babli_fashion/domain/super_admin/entities/business.dart';
import 'package:babli_fashion/domain/super_admin/repository/super_admin_repository.dart';
import 'package:babli_fashion/presentation/admin/helpers/admin_format.dart';
import 'package:babli_fashion/presentation/admin/widgets/admin_cards.dart';
import 'package:babli_fashion/presentation/admin/widgets/admin_feedback.dart';
import 'package:babli_fashion/presentation/admin/widgets/admin_form_theme.dart';
import 'package:babli_fashion/presentation/admin/widgets/admin_notice.dart';
import 'package:flutter/material.dart';

import '../../widgets/business_form.dart';
import '../../widgets/sa_ui.dart';

/// Edit the profile and branding (mirrored to `Public/profile` in the same
/// batch); lock or unlock the business.
class ProfileTab extends StatefulWidget {
  final BusinessRecord business;
  const ProfileTab({required this.business, super.key});

  @override
  State<ProfileTab> createState() => _ProfileTabState();
}

class _ProfileTabState extends State<ProfileTab> {
  final _repo = sl<SuperAdminRepository>();
  final _formKey = GlobalKey<FormState>();
  final _c = BusinessFormControllers();
  late final Stream<List<BusinessRecord>> _businesses = _repo.watchBusinesses();
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _c.load(widget.business.id, widget.business.profile);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) {
      showAdminMessage(context, 'Check the highlighted fields.', isError: true);
      return;
    }
    var profile = _c.toProfile();
    if (profile.tenantId != widget.business.profile.tenantId) {
      var confirmed = await showConfirmDialog(
        context,
        title: 'Change the tenant?',
        message: 'Sign-in for this business moves to the account pool "${profile.tenantId.isEmpty ? '(project pool)' : profile.tenantId}". '
          'Existing shopper and admin accounts stay in the old pool and will no longer reach this store. '
          'Rebuild the app with the new TENANT_ID.',
        confirmLabel: 'Change tenant',
        destructive: true,
      );
      if (!confirmed || !mounted) return;
    }
    setState(() => _saving = true);
    await runSaAction(context, () => _repo.updateProfile(widget.business.id, profile), success: 'Profile saved');
    if (mounted) setState(() => _saving = false);
  }

  /// Locks the business, or (when it is already locked) changes the lock
  /// mode and reason in place: no unlock in between, so moving from "Admin
  /// panel only" to "Admin panel and store" never reopens the admin panel.
  Future<void> _lock() async {
    var b = widget.business;
    var result = await showDialog<({String mode, String reason})>(
      context: context,
      builder: (_) => b.isLocked
        ? _LockDialog(initialMode: b.lockMode, initialReason: b.lockReason, changing: true)
        : const _LockDialog(),
    );
    if (result == null || !mounted) return;
    await runSaAction(
      context,
      () => _repo.setLock(b.id, locked: true, mode: result.mode, reason: result.reason),
      success: b.isLocked ? 'Lock changed' : 'Business locked',
    );
  }

  Future<void> _unlock() async {
    var confirmed = await showConfirmDialog(
      context,
      title: 'Unlock ${widget.business.name}?',
      message: 'The admin panel and the store work normally again.',
      confirmLabel: 'Unlock',
    );
    if (!confirmed || !mounted) return;
    await runSaAction(context, () => _repo.setLock(widget.business.id, locked: false), success: 'Business unlocked');
  }

  @override
  Widget build(BuildContext context) {
    var palette = context.palette;
    var b = widget.business;
    return StreamView<List<BusinessRecord>>(
      stream: _businesses,
      builder: (context, businesses) => AdminFormTheme(
        child: Form(
          key: _formKey,
          child: SaPageBody(
            maxWidth: 960,
            children: [
              AdminSection(
                title: 'Access',
                trailing: b.isLocked
                  ? Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        OutlinedButton.icon(
                          key: const ValueKey('change-lock'),
                          onPressed: _lock,
                          icon: const Icon(Icons.edit_outlined),
                          label: const Text('Change lock'),
                        ),
                        FilledButton.icon(
                          key: const ValueKey('unlock-business'),
                          onPressed: _unlock,
                          icon: const Icon(Icons.lock_open_rounded),
                          label: const Text('Unlock'),
                        ),
                      ],
                    )
                  : OutlinedButton.icon(
                      key: const ValueKey('lock-business'),
                      onPressed: _lock,
                      icon: const Icon(Icons.lock_outline_rounded),
                      label: const Text('Lock'),
                    ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (b.isLocked)
                      AdminNotice(
                        title: 'Locked: ${b.lockModeLabel}',
                        message: b.lockReason.isEmpty ? 'No reason recorded.' : 'Reason: ${b.lockReason}',
                        icon: Icons.lock_outline_rounded,
                        color: palette.danger,
                      )
                    else
                      const SaHint('Active: the admin panel and the store work normally. '
                        'Lock by hand when needed (e.g. AMC unpaid); nothing locks automatically.'),
                    const SizedBox(height: 8),
                    AdminInfoRow(label: 'Business id', value: b.id),
                    AdminInfoRow(label: 'Created', value: AdminFormat.dateTime(b.createdAt)),
                    AdminInfoRow(label: 'Last changed', value: AdminFormat.dateTime(b.updatedAt)),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              BusinessProfileFields(controllers: _c, creating: false, otherBusinesses: businesses),
              const SizedBox(height: 16),
              Align(
                alignment: Alignment.centerRight,
                child: FilledButton.icon(
                  key: const ValueKey('save-profile'),
                  onPressed: _saving ? null : _save,
                  icon: const Icon(Icons.save_outlined),
                  label: const Text('Save profile'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _LockDialog extends StatefulWidget {
  final String initialMode;
  final String initialReason;
  final bool changing;

  const _LockDialog({this.initialMode = 'admin', this.initialReason = '', this.changing = false});

  @override
  State<_LockDialog> createState() => _LockDialogState();
}

class _LockDialogState extends State<_LockDialog> {
  late final _reason = TextEditingController(text: widget.initialReason);
  late String _mode = widget.initialMode == 'all' ? 'all' : 'admin';

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    var canLock = _reason.text.trim().isNotEmpty;
    return AdminFormTheme(
      child: AlertDialog(
        title: Text(widget.changing ? 'Change lock' : 'Lock business'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              RadioGroup<String>(
                groupValue: _mode,
                onChanged: (v) => setState(() => _mode = v ?? 'admin'),
                child: const Column(
                  children: [
                    RadioListTile<String>(
                      value: 'admin',
                      title: Text('Admin panel only'),
                      subtitle: Text('Admins cannot make changes; the store keeps working.'),
                      contentPadding: EdgeInsets.zero,
                    ),
                    RadioListTile<String>(
                      value: 'all',
                      title: Text('Admin panel and store'),
                      subtitle: Text('Shoppers see "Store temporarily unavailable" and cannot order.'),
                      contentPadding: EdgeInsets.zero,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                key: const ValueKey('lock-reason'),
                controller: _reason,
                maxLength: 500,
                minLines: 2,
                maxLines: 4,
                decoration: const InputDecoration(labelText: 'Reason (required)', hintText: 'e.g. AMC unpaid since 1 Dec'),
                onChanged: (_) => setState(() {}),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
          FilledButton(
            key: const ValueKey('lock-confirm'),
            onPressed: canLock ? () => Navigator.of(context).pop((mode: _mode, reason: _reason.text.trim())) : null,
            child: Text(widget.changing ? 'Save lock' : 'Lock'),
          ),
        ],
      ),
    );
  }
}
