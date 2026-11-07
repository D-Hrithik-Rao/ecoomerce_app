import 'dart:async';

import 'package:babli_fashion/core/configs/theme/theme_extensions.dart';
import 'package:babli_fashion/core/di/locator.dart';
import 'package:babli_fashion/domain/super_admin/entities/business.dart';
import 'package:babli_fashion/domain/super_admin/entities/records.dart';
import 'package:babli_fashion/domain/super_admin/logic/amc_logic.dart';
import 'package:babli_fashion/domain/super_admin/logic/business_rules.dart';
import 'package:babli_fashion/domain/super_admin/logic/share_links.dart';
import 'package:babli_fashion/domain/super_admin/repository/super_admin_repository.dart';
import 'package:babli_fashion/presentation/admin/helpers/admin_format.dart';
import 'package:babli_fashion/presentation/admin/widgets/admin_cards.dart';
import 'package:babli_fashion/presentation/admin/widgets/admin_data_table.dart';
import 'package:babli_fashion/presentation/admin/widgets/admin_feedback.dart';
import 'package:babli_fashion/presentation/admin/widgets/admin_form_theme.dart';
import 'package:flutter/material.dart';

import '../../widgets/sa_ui.dart';

/// AMC periods, payments (receipts), payment links and reminders.
class AmcTab extends StatefulWidget {
  final BusinessRecord business;
  const AmcTab({required this.business, super.key});

  @override
  State<AmcTab> createState() => _AmcTabState();
}

class _AmcTabState extends State<AmcTab> {
  final _repo = sl<SuperAdminRepository>();
  late final Stream<List<AmcPeriod>> _periods = _repo.watchPeriods(widget.business.id);
  late final Stream<List<AmcPayment>> _payments = _repo.watchPayments(widget.business.id);
  late final Stream<PlatformBranding> _branding = _repo.watchBranding();
  PlatformBranding _brandingValue = const PlatformBranding();
  StreamSubscription<PlatformBranding> ? _brandingSub;
  StreamSubscription<PlatformDefaults> ? _defaultsSub;
  int _window = AmcLogic.reminderWindowDays(const PlatformDefaults().reminderDaysBefore);

  String get _bid => widget.business.id;

  @override
  void initState() {
    super.initState();
    _brandingSub = _branding.listen((b) => _brandingValue = b, onError: (_) {});
    _defaultsSub = _repo.watchDefaults().listen(
      (d) {
        var window = AmcLogic.reminderWindowDays(d.reminderDaysBefore);
        if (mounted && window != _window) setState(() => _window = window);
      },
      onError: (Object _) {},
    );
  }

  @override
  void dispose() {
    _brandingSub?.cancel();
    _defaultsSub?.cancel();
    super.dispose();
  }

  /// Asks before saving a period whose dates overlap another one (usually a
  /// typo; the summary follows the period with the latest end date).
  Future<bool> _confirmOverlap(List<AmcPeriod> periods, _PeriodInput input, {String ? exceptId}) async {
    var clashes = periods
      .where((p) => p.id != exceptId && AmcLogic.overlaps(input.startDate, input.endDate, p.startDate, p.endDate))
      .toList();
    if (clashes.isEmpty) return true;
    return showConfirmDialog(
      context,
      title: 'Periods overlap',
      message: '${_d(input.startDate)} – ${_d(input.endDate)} overlaps '
        '${clashes.map((p) => '${_d(p.startDate)} – ${_d(p.endDate)}').join(', ')}. Save anyway?',
      confirmLabel: 'Save anyway',
    );
  }

  Future<void> _editPeriod(List<AmcPeriod> periods, AmcPeriod period) async {
    var result = await showDialog<_PeriodInput>(
      context: context,
      builder: (_) => _PeriodDialog(
        title: 'Edit AMC period',
        startDate: period.startDate,
        endDate: period.endDate,
        amount: period.amount,
        notes: period.notes,
        hint: 'Correct a wrong date or amount. Payments already recorded '
          '(${AdminFormat.currency(period.paidAmount)}) stay as they are.',
      ),
    );
    if (result == null || !mounted) return;
    if (!await _confirmOverlap(periods, result, exceptId: period.id) || !mounted) return;
    await runSaAction(
      context,
      () => _repo.updatePeriod(_bid, period.id, startDate: result.startDate, endDate: result.endDate, amount: result.amount, notes: result.notes),
      success: 'Period updated',
    );
  }

  Future<void> _newPeriod(List<AmcPeriod> periods, {AmcPeriod ? renewOf}) async {
    var today = DateTime.now();
    String start;
    String end;
    if (renewOf != null) {
      var next = AmcLogic.renewal(renewOf.endDate);
      start = next.startDate;
      end = next.endDate;
    } else {
      start = AmcLogic.formatDate(today);
      end = AmcLogic.formatDate(AmcLogic.oneYearFrom(today));
    }
    var result = await showDialog<_PeriodInput>(
      context: context,
      builder: (_) => _PeriodDialog(
        title: renewOf == null ? 'New AMC period' : 'Renew AMC',
        startDate: start,
        endDate: end,
        amount: renewOf?.amount,
      ),
    );
    if (result == null || !mounted) return;
    if (!await _confirmOverlap(periods, result) || !mounted) return;
    await runSaAction(
      context,
      () => _repo.createPeriod(_bid, startDate: result.startDate, endDate: result.endDate, amount: result.amount, notes: result.notes),
      success: renewOf == null ? 'Period created' : 'AMC renewed',
    );
  }

  Future<void> _recordPayment(AmcPeriod period) async {
    var result = await showDialog<_PaymentInput>(context: context, builder: (_) => _PaymentDialog(period: period));
    if (result == null || !mounted) return;
    // Payments can not be edited or deleted (they are receipts), so a typo
    // such as 50000 for 5000 is caught here.
    if (result.amount > period.outstanding) {
      var confirmed = await showConfirmDialog(
        context,
        title: 'More than the outstanding amount',
        message: '${AdminFormat.currency(result.amount)} is more than the ${AdminFormat.currency(period.outstanding)} '
          'outstanding for this period. Payments can not be changed once recorded. Record it anyway?',
        confirmLabel: 'Record anyway',
      );
      if (!confirmed || !mounted) return;
    }
    String ? receipt;
    var ok = await runSaAction(context, () async {
      receipt = await _repo.recordPayment(
        _bid,
        periodId: period.id,
        amount: result.amount,
        mode: result.mode,
        reference: result.reference,
        receivedAt: result.receivedAt,
      );
    });
    if (ok && mounted) showAdminMessage(context, 'Payment recorded. Receipt $receipt');
  }

  Future<void> _paymentLink(AmcPeriod period) async {
    var url = await showDialog<String>(
      context: context,
      builder: (_) => _PaymentLinkDialog(initial: period.paymentLinkUrl),
    );
    if (url == null || !mounted) return;
    await runSaAction(context, () => _repo.setPaymentLink(_bid, period.id, url),
      success: url.isEmpty ? 'Payment link removed' : 'Payment link saved');
  }

  void _remind(AmcPeriod ? period, {required bool whatsApp}) {
    var b = widget.business;
    var message = ShareLinks.amcReminder(business: b, period: period, today: DateTime.now(), branding: _brandingValue);
    var uri = whatsApp
      ? ShareLinks.whatsApp(phone: b.profile.contact.phone, text: '${message.subject}\n\n${message.body}')
      : ShareLinks.email(to: b.profile.contact.email, subject: message.subject, body: message.body);
    unawaited(openExternal(context, uri));
  }

  @override
  Widget build(BuildContext context) {
    var palette = context.palette;
    var today = DateTime.now();
    return StreamView<List<AmcPeriod>>(
      stream: _periods,
      builder: (context, periods) {
        var current = AmcLogic.currentPeriod<AmcPeriod>(periods, endDate: (p) => p.endDate, startDate: (p) => p.startDate);
        // Reminders run against the date the AMC is valid through: an unpaid
        // renewal does not count until it is paid (AmcLogic.coveredUntil).
        var validUntil = AmcLogic.coveredUntil<AmcPeriod>(periods,
          endDate: (p) => p.endDate, startDate: (p) => p.startDate, isPaid: (p) => p.paymentStatus == 'paid');
        var state = current == null ? 'none' : AmcLogic.state(validUntil, today, windowDays: _window);
        var left = current == null ? null : AmcLogic.daysLeft(validUntil, today);
        return SaPageBody(
          children: [
            AdminSection(
              title: 'Current AMC',
              trailing: AmcStatePill(state: state),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (current == null)
                    const SaHint('No AMC period yet. Create the first period below.')
                  else ...[
                    AdminInfoRow(label: 'Period', value: '${_d(current.startDate)} – ${_d(current.endDate)}'),
                    if (validUntil != null && validUntil != current.endDate)
                      AdminInfoRow(label: 'Valid through', value: _d(validUntil)),
                    AdminInfoRow(
                      label: validUntil == current.endDate ? 'Ends' : 'Cover ends',
                      value: left == null ? '—' : left < 0 ? '${-left} days ago' : left == 0 ? 'Today' : 'In $left days',
                    ),
                    AdminInfoRow(label: 'Amount', value: AdminFormat.currency(current.amount)),
                    AdminInfoRow(label: 'Paid', value: AdminFormat.currency(current.paidAmount)),
                    AdminInfoRow(label: 'Outstanding', value: AdminFormat.currency(current.outstanding), emphasize: true),
                  ],
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      OutlinedButton.icon(
                        key: const ValueKey('remind-email'),
                        onPressed: () => _remind(current, whatsApp: false),
                        icon: const Icon(Icons.mail_outline_rounded),
                        label: const Text('Send reminder by email'),
                      ),
                      OutlinedButton.icon(
                        onPressed: () => _remind(current, whatsApp: true),
                        icon: const Icon(Icons.chat_outlined),
                        label: const Text('Send reminder on WhatsApp'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  const SaHint('Reminders open your mail or WhatsApp app with the text filled in; nothing is sent automatically '
                    'on the free plan. Nothing ever locks automatically either.'),
                ],
              ),
            ),
            const SizedBox(height: 12),
            AdminSection(
              title: 'Periods',
              trailing: Wrap(spacing: 8, children: [
                if (current != null)
                  OutlinedButton.icon(
                    key: const ValueKey('renew-amc'),
                    onPressed: () => _newPeriod(periods, renewOf: current),
                    icon: const Icon(Icons.autorenew_rounded),
                    label: const Text('Renew'),
                  ),
                FilledButton.icon(
                  key: const ValueKey('new-period'),
                  onPressed: () => _newPeriod(periods),
                  icon: const Icon(Icons.add_rounded),
                  label: const Text('New period'),
                ),
              ]),
              child: periods.isEmpty
                ? Text('No periods yet.', style: TextStyle(color: palette.textMuted))
                : AdminResponsiveTable<AmcPeriod>(
                    rows: periods,
                    columns: [
                      AdminDataColumn(label: 'Period', cell: (context, p) => Text('${_d(p.startDate)} – ${_d(p.endDate)}')),
                      AdminDataColumn(label: 'Amount', numeric: true, cell: (context, p) => Text(AdminFormat.currency(p.amount))),
                      AdminDataColumn(label: 'Paid', numeric: true, cell: (context, p) => Text(AdminFormat.currency(p.paidAmount))),
                      AdminDataColumn(label: 'Status', cell: (context, p) => PaymentStatusPill(status: p.paymentStatus)),
                      AdminDataColumn(label: 'Payment link', cell: (context, p) => Text(p.paymentLinkUrl.isEmpty ? '—' : 'Set')),
                      AdminDataColumn(label: '', cell: (context, p) => _periodActions(p, periods)),
                    ],
                    cardBuilder: (context, p) => Card(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(14, 10, 8, 6),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(children: [
                              Expanded(
                                child: Text('${_d(p.startDate)} – ${_d(p.endDate)}',
                                  style: TextStyle(color: palette.textPrimary, fontWeight: FontWeight.w700)),
                              ),
                              PaymentStatusPill(status: p.paymentStatus),
                            ]),
                            const SizedBox(height: 4),
                            Text(
                              '${AdminFormat.currency(p.paidAmount)} of ${AdminFormat.currency(p.amount)} paid'
                              '${p.notes.isEmpty ? '' : ' · ${p.notes}'}',
                              style: TextStyle(color: palette.textMuted, fontSize: 13),
                            ),
                            _periodActions(p, periods, wrap: true),
                          ],
                        ),
                      ),
                    ),
                  ),
            ),
            const SizedBox(height: 12),
            AdminSection(
              title: 'Payments',
              child: StreamView<List<AmcPayment>>(
                stream: _payments,
                compact: true,
                builder: (context, payments) {
                  if (payments.isEmpty) return Text('No payments recorded.', style: TextStyle(color: palette.textMuted));
                  String periodOf(AmcPayment pay) {
                    var match = periods.where((p) => p.id == pay.periodId);
                    return match.isEmpty ? pay.periodId : '${_d(match.first.startDate)} – ${_d(match.first.endDate)}';
                  }

                  return AdminResponsiveTable<AmcPayment>(
                    rows: payments,
                    columns: [
                      AdminDataColumn(label: 'Receipt', cell: (context, pay) => SelectableText(pay.receiptNo)),
                      AdminDataColumn(label: 'Received', cell: (context, pay) => Text(AdminFormat.date(pay.receivedAt))),
                      AdminDataColumn(label: 'Amount', numeric: true, cell: (context, pay) => Text(AdminFormat.currency(pay.amount))),
                      AdminDataColumn(label: 'Mode', cell: (context, pay) => Text(AmcPayment.modeLabel(pay.mode))),
                      AdminDataColumn(label: 'Reference', cell: (context, pay) => Text(pay.reference.isEmpty ? '—' : pay.reference)),
                      AdminDataColumn(label: 'Period', cell: (context, pay) => Text(periodOf(pay))),
                    ],
                    cardBuilder: (context, pay) => Card(
                      child: ListTile(
                        title: Text('${pay.receiptNo} · ${AdminFormat.currency(pay.amount)}'),
                        subtitle: Text([
                          AdminFormat.date(pay.receivedAt),
                          AmcPayment.modeLabel(pay.mode),
                          if (pay.reference.isNotEmpty) pay.reference,
                        ].join(' · ')),
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        );
      },
    );
  }

  /// The period's actions: one row in the table (a wrapping cell would
  /// overflow the fixed row height), wrapping on the narrow-screen cards.
  Widget _periodActions(AmcPeriod p, List<AmcPeriod> periods, {bool wrap = false}) {
    var actions = [
      TextButton(
        key: ValueKey('record-payment-${p.id}'),
        onPressed: p.outstanding > 0 ? () => _recordPayment(p) : null,
        child: const Text('Record payment'),
      ),
      TextButton(onPressed: () => _paymentLink(p), child: Text(p.paymentLinkUrl.isEmpty ? 'Add payment link' : 'Payment link')),
      TextButton(
        key: ValueKey('edit-period-${p.id}'),
        onPressed: () => _editPeriod(periods, p),
        child: const Text('Edit'),
      ),
    ];
    if (wrap) return Wrap(spacing: 4, children: actions);
    return Row(mainAxisSize: MainAxisSize.min, children: actions);
  }

  static String _d(String iso) => AdminFormat.date(AmcLogic.parseDate(iso));
}

// ----------------------------------------------------------------- Dialogs

class _PeriodInput {
  final String startDate;
  final String endDate;
  final num amount;
  final String notes;
  const _PeriodInput(this.startDate, this.endDate, this.amount, this.notes);
}

class _PeriodDialog extends StatefulWidget {
  final String title;
  final String startDate;
  final String endDate;
  final num ? amount;
  final String notes;
  final String ? hint;

  const _PeriodDialog({
    required this.title,
    required this.startDate,
    required this.endDate,
    this.amount,
    this.notes = '',
    this.hint,
  });

  @override
  State<_PeriodDialog> createState() => _PeriodDialogState();
}

class _PeriodDialogState extends State<_PeriodDialog> {
  final _formKey = GlobalKey<FormState>();
  late final _start = TextEditingController(text: widget.startDate);
  late final _end = TextEditingController(text: widget.endDate);
  late final _amount = TextEditingController(text: widget.amount == null ? '' : _num(widget.amount!));
  late final _notes = TextEditingController(text: widget.notes);

  static String _num(num n) => n == n.truncate() ? n.toInt().toString() : n.toString();

  @override
  void dispose() {
    _start.dispose();
    _end.dispose();
    _amount.dispose();
    _notes.dispose();
    super.dispose();
  }

  String ? _dateError(String ? v) => AmcLogic.parseDate(v) == null ? 'Use YYYY-MM-DD' : null;

  @override
  Widget build(BuildContext context) {
    return AdminFormTheme(
      child: AlertDialog(
        title: Text(widget.title),
        content: SizedBox(
          width: 420,
          child: Form(
            key: _formKey,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (widget.hint != null) ...[
                    SaHint(widget.hint!),
                    const SizedBox(height: 12),
                  ],
                  _DateField(controller: _start, label: 'Start date', validator: _dateError, fieldKey: const ValueKey('period-start')),
                  const SizedBox(height: 12),
                  _DateField(
                    controller: _end,
                    label: 'End date (last day covered)',
                    fieldKey: const ValueKey('period-end'),
                    validator: (v) {
                      var error = _dateError(v);
                      if (error != null) return error;
                      if (v!.trim().compareTo(_start.text.trim()) < 0) return 'Must not be before the start date';
                      if (AmcLogic.parseDate(_start.text) == null) return null;
                      return AmcLogic.periodError(_start.text.trim(), v.trim(), 0);
                    },
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    key: const ValueKey('period-amount'),
                    controller: _amount,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(labelText: 'Amount (₹)'),
                    validator: (v) => BusinessRules.amount(v),
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: _notes,
                    maxLength: 2000,
                    minLines: 1,
                    maxLines: 3,
                    decoration: const InputDecoration(labelText: 'Notes (optional)'),
                  ),
                ],
              ),
            ),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
          FilledButton(
            key: const ValueKey('period-save'),
            onPressed: () {
              if (!_formKey.currentState!.validate()) return;
              Navigator.of(context).pop(_PeriodInput(
                _start.text.trim(),
                _end.text.trim(),
                num.parse(_amount.text.trim()),
                _notes.text.trim(),
              ));
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }
}

class _DateField extends StatelessWidget {
  final TextEditingController controller;
  final String label;
  final String ? Function(String ?) validator;
  final Key ? fieldKey;

  const _DateField({required this.controller, required this.label, required this.validator, this.fieldKey});

  @override
  Widget build(BuildContext context) {
    return TextFormField(
      key: fieldKey,
      controller: controller,
      decoration: InputDecoration(
        labelText: label,
        hintText: 'YYYY-MM-DD',
        suffixIcon: IconButton(
          tooltip: 'Pick a date',
          icon: const Icon(Icons.calendar_month_outlined),
          onPressed: () async {
            var initial = AmcLogic.parseDate(controller.text) ?? DateTime.now();
            var picked = await showDatePicker(
              context: context,
              initialDate: initial,
              firstDate: DateTime(2020),
              lastDate: DateTime(2100),
            );
            if (picked != null) controller.text = AmcLogic.formatDate(picked);
          },
        ),
      ),
      validator: validator,
    );
  }
}

class _PaymentInput {
  final num amount;
  final String mode;
  final String reference;
  final DateTime receivedAt;
  const _PaymentInput(this.amount, this.mode, this.reference, this.receivedAt);
}

class _PaymentDialog extends StatefulWidget {
  final AmcPeriod period;
  const _PaymentDialog({required this.period});

  @override
  State<_PaymentDialog> createState() => _PaymentDialogState();
}

class _PaymentDialogState extends State<_PaymentDialog> {
  final _formKey = GlobalKey<FormState>();
  late final _amount = TextEditingController(text: _num(widget.period.outstanding));
  final _reference = TextEditingController();
  late final _date = TextEditingController(text: AmcLogic.formatDate(DateTime.now()));
  String _mode = 'bank';

  static String _num(num n) => n == n.truncate() ? n.toInt().toString() : n.toStringAsFixed(2);

  @override
  void dispose() {
    _amount.dispose();
    _reference.dispose();
    _date.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    var p = widget.period;
    return AdminFormTheme(
      child: AlertDialog(
        title: const Text('Record payment'),
        content: SizedBox(
          width: 420,
          child: Form(
            key: _formKey,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SaHint('Period ${p.startDate} to ${p.endDate}: ${AdminFormat.currency(p.outstanding)} outstanding. '
                    'A receipt number (AMC/<financial year>/NNNN) is assigned automatically.'),
                  const SizedBox(height: 12),
                  TextFormField(
                    key: const ValueKey('payment-amount'),
                    controller: _amount,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(labelText: 'Amount received (₹)'),
                    validator: (v) => BusinessRules.amount(v, positive: true),
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    initialValue: _mode,
                    decoration: const InputDecoration(labelText: 'Mode'),
                    items: [
                      for (var m in AmcPayment.modes) DropdownMenuItem(value: m, child: Text(AmcPayment.modeLabel(m))),
                    ],
                    onChanged: (v) => setState(() => _mode = v ?? 'bank'),
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: _reference,
                    maxLength: 200,
                    decoration: const InputDecoration(labelText: 'Reference (UTR, cheque no., …)'),
                  ),
                  _DateField(
                    controller: _date,
                    label: 'Date received',
                    validator: (v) {
                      var d = AmcLogic.parseDate(v);
                      if (d == null) return 'Use YYYY-MM-DD';
                      if (d.isAfter(DateTime.now())) return 'Cannot be in the future';
                      return null;
                    },
                  ),
                ],
              ),
            ),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
          FilledButton(
            key: const ValueKey('payment-save'),
            onPressed: () {
              if (!_formKey.currentState!.validate()) return;
              var day = AmcLogic.parseDate(_date.text)!;
              // Noon local time keeps the calendar date in every time zone
              // near India.
              var receivedAt = DateTime(day.year, day.month, day.day, 12);
              Navigator.of(context).pop(_PaymentInput(num.parse(_amount.text.trim()), _mode, _reference.text.trim(), receivedAt));
            },
            child: const Text('Record'),
          ),
        ],
      ),
    );
  }
}

class _PaymentLinkDialog extends StatefulWidget {
  final String initial;
  const _PaymentLinkDialog({required this.initial});

  @override
  State<_PaymentLinkDialog> createState() => _PaymentLinkDialogState();
}

class _PaymentLinkDialogState extends State<_PaymentLinkDialog> {
  final _formKey = GlobalKey<FormState>();
  late final _url = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _url.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AdminFormTheme(
      child: AlertDialog(
        title: const Text('Razorpay payment link'),
        content: SizedBox(
          width: 460,
          child: Form(
            key: _formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SaHint('Create the payment link in your Razorpay dashboard (Payment Links, free plan) for the '
                  'outstanding amount and paste it here. The business admin sees "Pay now"; record the payment here '
                  'once Razorpay shows it as paid.'),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _url,
                  keyboardType: TextInputType.url,
                  decoration: const InputDecoration(labelText: 'Link (https://rzp.io/…)', helperText: 'Leave empty to remove the link.'),
                  validator: BusinessRules.optionalHttpsUrl,
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
          FilledButton(
            onPressed: () {
              if (!_formKey.currentState!.validate()) return;
              Navigator.of(context).pop(_url.text.trim());
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }
}
