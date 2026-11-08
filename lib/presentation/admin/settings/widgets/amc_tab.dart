import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../core/configs/theme/theme_extensions.dart';
import '../../../../domain/business/entities/amc.dart';
import '../../helpers/admin_format.dart';
import '../../widgets/admin_cards.dart';
import '../../widgets/admin_feedback.dart';
import '../../widgets/admin_states.dart';
import '../../widgets/status_chips.dart';
import '../bloc/admin_settings_cubits.dart';

/// Opens a payment link in the browser; false when it can't be opened.
typedef OpenPaymentLink = Future<bool> Function(Uri url);

Future<bool> _launch(Uri url) => launchUrl(url, mode: LaunchMode.externalApplication);

/// Settings → AMC: the current period, its end date and payment status,
/// "Pay now" when the platform sent a payment link, and the payments with
/// their receipt numbers. Reminders only: nothing is locked by the app.
class AmcTab extends StatelessWidget {
  final DateTime ? today;
  final OpenPaymentLink openLink;

  const AmcTab({this.today, this.openLink = _launch, super.key});

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<AmcCubit, SettingsSectionState<AmcOverview>>(
      builder: (context, state) {
        if (state.loading) return const AdminLoadingView(message: 'Loading AMC…');
        var overview = state.data;
        if (overview == null) {
          return AdminErrorView(
            message: state.error ?? 'Could not load the AMC details.',
            onRetry: () => context.read<AmcCubit>().load(),
          );
        }
        return _AmcContent(overview: overview, today: today ?? DateTime.now(), openLink: openLink);
      },
    );
  }
}

/// Label and color for an AMC state.
({String label, Color color}) amcStateStyle(BuildContext context, AmcState state) {
  var palette = context.palette;
  switch (state) {
    case AmcState.ok:
      return (label: 'Active', color: palette.success);
    case AmcState.expiring:
      return (label: 'Expiring soon', color: palette.warning);
    case AmcState.expired:
      return (label: 'Expired', color: palette.danger);
    case AmcState.none:
      return (label: 'Not set up', color: palette.textMuted);
  }
}

String paymentStatusLabel(String status) {
  switch (status) {
    case 'paid':
      return 'Paid';
    case 'partial':
      return 'Partly paid';
    case 'unpaid':
      return 'Unpaid';
    default:
      return '—';
  }
}

class _AmcContent extends StatelessWidget {
  final AmcOverview overview;
  final DateTime today;
  final OpenPaymentLink openLink;

  const _AmcContent({required this.overview, required this.today, required this.openLink});

  @override
  Widget build(BuildContext context) {
    var palette = context.palette;
    var period = overview.currentPeriod;
    if (period == null) {
      return const AdminEmptyView(
        icon: Icons.event_note_outlined,
        title: 'No AMC period yet',
        message: 'Your platform provider has not set up an AMC period for this store.',
      );
    }
    var state = overview.stateOn(today);
    var style = amcStateStyle(context, state);
    var daysLeft = overview.daysLeftOn(today);
    var paymentStatus = overview.effectivePaymentStatus;
    var payments = overview.payments;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
      children: [
        AdminSection(
          title: 'Current period',
          trailing: StatusPill(label: style.label, color: style.color),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AdminInfoRow(label: 'Period', value: '${_date(period.startDate)} – ${_date(period.endDate)}'),
              AdminInfoRow(
                label: 'Valid through',
                value: '${_date(overview.effectiveEndDate)}${daysLeft == null ? '' : ' (${_daysText(daysLeft)})'}',
                emphasize: state == AmcState.expiring || state == AmcState.expired,
              ),
              AdminInfoRow(label: 'Payment status', value: paymentStatusLabel(paymentStatus)),
              AdminInfoRow(label: 'Amount', value: AdminFormat.currency(period.amount)),
              AdminInfoRow(label: 'Paid', value: AdminFormat.currency(period.paidAmount)),
              if (period.outstanding > 0)
                AdminInfoRow(label: 'Outstanding', value: AdminFormat.currency(period.outstanding), emphasize: true),
              if (period.notes.isNotEmpty) AdminInfoRow(label: 'Notes', value: period.notes),
              if (period.paymentLinkUrl.isNotEmpty && paymentStatus != 'paid') ...[
                const SizedBox(height: 12),
                Align(
                  alignment: Alignment.centerRight,
                  child: FilledButton.icon(
                    key: const ValueKey('amc-pay-now'),
                    onPressed: () async {
                      var opened = await openLink(Uri.parse(period.paymentLinkUrl));
                      if (!opened && context.mounted) {
                        showAdminMessage(context, "Couldn't open the payment link.", isError: true);
                      }
                    },
                    icon: const Icon(Icons.open_in_new_rounded),
                    label: const Text('Pay now'),
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 16),
        AdminSection(
          title: 'Payment history',
          child: payments.isEmpty
            ? Text('No payments recorded yet.', style: TextStyle(color: palette.textMuted))
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var i = 0; i < payments.length; i++) ...[
                    if (i > 0) const Divider(),
                    _PaymentRow(payment: payments[i]),
                  ],
                ],
              ),
        ),
        if (overview.periods.length > 1) ...[
          const SizedBox(height: 16),
          AdminSection(
            title: 'All periods',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var p in overview.periods)
                  AdminInfoRow(
                    label: '${_date(p.startDate)} – ${_date(p.endDate)}',
                    value: '${AdminFormat.currency(p.amount)} · ${paymentStatusLabel(p.paymentStatus)}',
                  ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  static String _daysText(int days) {
    if (days == 0) return 'today';
    if (days > 0) return 'in ${AdminFormat.plural(days, 'day')}';
    return '${AdminFormat.plural(-days, 'day')} ago';
  }
}

String _date(String isoDate) {
  var date = AmcOverview.parseDate(isoDate);
  return date == null ? (isoDate.isEmpty ? '—' : isoDate) : AdminFormat.date(date);
}

class _PaymentRow extends StatelessWidget {
  final AmcPaymentEntity payment;

  const _PaymentRow({required this.payment});

  @override
  Widget build(BuildContext context) {
    var palette = context.palette;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  payment.receiptNo.isEmpty ? 'Receipt pending' : 'Receipt ${payment.receiptNo}',
                  style: TextStyle(color: palette.textPrimary, fontWeight: FontWeight.w500),
                ),
                const SizedBox(height: 2),
                Text(
                  '${AdminFormat.date(payment.receivedAt)} · ${payment.modeLabel}'
                  '${payment.reference.isEmpty ? '' : ' · ${payment.reference}'}',
                  style: TextStyle(color: palette.textMuted, fontSize: 12),
                ),
              ],
            ),
          ),
          Text(
            AdminFormat.currency(payment.amount),
            style: TextStyle(color: palette.textPrimary, fontWeight: FontWeight.w700),
          ),
        ],
      ),
    );
  }
}
