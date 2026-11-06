import 'package:babli_fashion/core/di/locator.dart';
import 'package:babli_fashion/domain/super_admin/entities/business.dart';
import 'package:babli_fashion/domain/super_admin/logic/business_rules.dart';
import 'package:babli_fashion/domain/super_admin/repository/super_admin_repository.dart';
import 'package:babli_fashion/presentation/admin/widgets/admin_cards.dart';
import 'package:babli_fashion/presentation/admin/widgets/admin_feedback.dart';
import 'package:babli_fashion/presentation/admin/widgets/admin_form_theme.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../super_admin_router.dart';
import '../widgets/business_form.dart';
import '../widgets/sa_shell.dart';
import '../widgets/sa_ui.dart';

/// Creates `Businesses/{bid}`, `Public/profile`, `Settings/store` and
/// `Integrations/cod` (not allowed) in one batch.
class CreateBusinessPage extends StatefulWidget {
  const CreateBusinessPage({super.key});

  @override
  State<CreateBusinessPage> createState() => _CreateBusinessPageState();
}

class _CreateBusinessPageState extends State<CreateBusinessPage> {
  final _repo = sl<SuperAdminRepository>();
  final _formKey = GlobalKey<FormState>();
  final _c = BusinessFormControllers();
  final _shippingFee = TextEditingController(text: '99');
  final _freeAbove = TextEditingController();
  late final Stream<List<BusinessRecord>> _businesses = _repo.watchBusinesses();
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _repo.getDefaults().then((d) {
      if (mounted && _shippingFee.text == '99') _shippingFee.text = _formatNum(d.defaultShippingFee);
    }).catchError((_) {});
  }

  static String _formatNum(num n) => n == n.truncate() ? n.toInt().toString() : n.toString();

  @override
  void dispose() {
    _c.dispose();
    _shippingFee.dispose();
    _freeAbove.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) {
      showAdminMessage(context, 'Check the highlighted fields.', isError: true);
      return;
    }
    var bid = _c.businessId.text.trim();
    var freeAbove = _freeAbove.text.trim();
    setState(() => _saving = true);
    var ok = await runSaAction(context, () => _repo.createBusiness(NewBusiness(
      businessId: bid,
      profile: _c.toProfile(),
      shippingFee: num.parse(_shippingFee.text.trim()),
      freeShippingAbove: freeAbove.isEmpty ? null : num.parse(freeAbove),
    )), success: 'Business "$bid" created');
    if (!mounted) return;
    setState(() => _saving = false);
    if (ok) context.go(SuperAdminRoutes.business(bid));
  }

  @override
  Widget build(BuildContext context) {
    return SaPage(
      title: 'Create business',
      body: StreamView<List<BusinessRecord>>(
        stream: _businesses,
        builder: (context, businesses) => AdminFormTheme(
          child: Form(
            key: _formKey,
            child: SaPageBody(
              maxWidth: 960,
              children: [
                BusinessProfileFields(controllers: _c, creating: true, otherBusinesses: businesses),
                const SizedBox(height: 12),
                AdminSection(
                  title: 'Shipping',
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      TextFormField(
                        key: const ValueKey('field-shipping'),
                        controller: _shippingFee,
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        decoration: const InputDecoration(labelText: 'Shipping fee (₹)'),
                        validator: (v) => BusinessRules.amount(v, max: 100000),
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: _freeAbove,
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        decoration: const InputDecoration(
                          labelText: 'Free shipping above (₹, optional)',
                          helperText: 'Leave empty for no free shipping.',
                        ),
                        validator: (v) => BusinessRules.amount(v, allowEmpty: true),
                      ),
                      const SizedBox(height: 8),
                      const SaHint('Cash on Delivery is created switched off and not allowed. '
                        'Allow it in the business\'s "Shipping & payments" tab; the business admin then switches it on.'),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                Align(
                  alignment: Alignment.centerRight,
                  child: FilledButton.icon(
                    key: const ValueKey('create-business-submit'),
                    onPressed: _saving ? null : _submit,
                    icon: _saving
                      ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.add_business_outlined),
                    label: const Text('Create business'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
