import 'package:babli_fashion/core/configs/theme/theme_extensions.dart';
import 'package:babli_fashion/domain/admin/entities/admin_order.dart';
import 'package:babli_fashion/domain/order/entities/order_stage.dart';
import 'package:babli_fashion/domain/order/order_stage_flow.dart';
import 'package:babli_fashion/presentation/admin/helpers/admin_format.dart';
import 'package:babli_fashion/presentation/admin/widgets/admin_app_bar.dart';
import 'package:babli_fashion/presentation/admin/widgets/admin_cards.dart';
import 'package:babli_fashion/presentation/admin/widgets/admin_feedback.dart';
import 'package:babli_fashion/presentation/admin/widgets/status_chips.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../bloc/admin_order_detail_cubit.dart';
import '../bloc/admin_order_detail_state.dart';
import '../helpers/order_display.dart';
import '../../widgets/admin_notice.dart';
import '../widgets/admin_order_line_item.dart';
import '../widgets/admin_order_timeline.dart';

const _paymentNote =
  'No payment records. The app does not collect online payments, so payment confirmation '
  'and refunds are not available here — they require a payment provider verified on a '
  'trusted backend.';

/// Everything about one order, with the status changes allowed from its
/// current stage. When the order changed while the page was open it pops
/// with the updated [AdminOrderEntity] (also on system back); otherwise it
/// pops with null. Use [open] to push it and await that result.
class AdminOrderDetailPage extends StatelessWidget {
  final AdminOrderEntity order;
  const AdminOrderDetailPage({required this.order, super.key});

  /// Pushes the page; completes with the updated order when it changed, or
  /// null. Callers should reload their data when the result is not null.
  static Future<AdminOrderEntity ?> open(BuildContext context, AdminOrderEntity order) {
    return Navigator.of(context).push<AdminOrderEntity>(
      MaterialPageRoute(builder: (context) => AdminOrderDetailPage(order: order)),
    );
  }

  @override
  Widget build(BuildContext context) {
    return BlocProvider(
      // Orders from a list do not include the server price check, so the
      // order is read once more when the screen opens. A failure only shows
      // in the Totals section; the order on screen stays usable.
      create: (context) => AdminOrderDetailCubit(order)..reload(),
      child: const _AdminOrderDetailView(),
    );
  }
}

class _AdminOrderDetailView extends StatefulWidget {
  const _AdminOrderDetailView();

  @override
  State<_AdminOrderDetailView> createState() => _AdminOrderDetailViewState();
}

class _AdminOrderDetailViewState extends State<_AdminOrderDetailView> {
  final _refreshKey = GlobalKey<RefreshIndicatorState>();

  @override
  Widget build(BuildContext context) {
    var palette = context.palette;
    return BlocBuilder<AdminOrderDetailCubit, AdminOrderDetailState>(
      builder: (context, state) {
        return PopScope<Object?>(
          canPop: !state.changed && !state.isUpdating,
          onPopInvokedWithResult: _onPopInvoked,
          child: Scaffold(
            appBar: AdminAppBar(
              title: 'Order #${state.order.code}',
              showAccountMenu: false,
              actions: [
                IconButton(
                  tooltip: 'Reload order',
                  onPressed: state.isUpdating ? null : _refresh,
                  icon: const Icon(Icons.refresh_rounded),
                ),
              ],
            ),
            body: RefreshIndicator(
              key: _refreshKey,
              color: palette.primary,
              backgroundColor: palette.secondBackground,
              onRefresh: _reload,
              child: LayoutBuilder(
                builder: (context, constraints) => _content(state, constraints.maxWidth),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _content(AdminOrderDetailState state, double width) {
    var order = state.order;
    var summary = _SummarySection(order: order);
    var cancellation = order.stage == OrderStage.cancelled ? _CancellationSection(order: order) : null;
    var actions = _StatusActionsSection(state: state, onSelect: _changeStage);
    var items = _ItemsSection(order: order);
    var totals = _TotalsSection(order: order, priceCheck: state.priceCheck);
    var customer = _CustomerSection(order: order);
    var shipping = _ShippingSection(order: order);
    const payment = AdminSection(
      title: 'Payment',
      child: _PaymentNote(),
    );
    var timeline = _TimelineSection(order: order);

    if (width < 900) {
      var sections = <Widget>[
        summary,
        if (cancellation != null) cancellation,
        actions,
        items,
        totals,
        customer,
        shipping,
        payment,
        timeline,
      ];
      return ListView.separated(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        itemCount: sections.length,
        separatorBuilder: (context, index) => const SizedBox(height: 16),
        itemBuilder: (context, index) => sections[index],
      );
    }

    var horizontal = width > 1248 ? (width - 1200) / 2 : 24.0;
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: EdgeInsets.fromLTRB(horizontal, 16, horizontal, 32),
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              flex: 3,
              child: _column([items, totals, shipping, payment]),
            ),
            const SizedBox(width: 16),
            Expanded(
              flex: 2,
              child: _column([
                summary,
                if (cancellation != null) cancellation,
                actions,
                customer,
                timeline,
              ]),
            ),
          ],
        ),
      ],
    );
  }

  Widget _column(List<Widget> sections) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < sections.length; i++) ...[
          if (i > 0) const SizedBox(height: 16),
          sections[i],
        ],
      ],
    );
  }

  void _onPopInvoked(bool didPop, Object ? result) {
    if (didPop) return;
    var state = context.read<AdminOrderDetailCubit>().state;
    if (state.isUpdating) {
      showAdminMessage(context, 'Wait until the status update finishes.');
      return;
    }
    Navigator.of(context).pop(state.changed ? state.order : null);
  }

  Future<void> _refresh() async {
    var indicator = _refreshKey.currentState;
    if (indicator != null) {
      await indicator.show();
    } else {
      await _reload();
    }
  }

  Future<void> _reload() async {
    var error = await context.read<AdminOrderDetailCubit>().reload();
    if (!mounted) return;
    if (error != null) showAdminMessage(context, error, isError: true);
  }

  Future<void> _changeStage(OrderStage next) async {
    var cubit = context.read<AdminOrderDetailCubit>();
    var order = cubit.state.order;
    var cancelling = next == OrderStage.cancelled;

    String ? reason;
    if (cancelling) {
      reason = await showTextInputDialog(
        context,
        title: 'Cancel order #${order.code}',
        message: 'Why is this order being cancelled? The reason is saved with the order.',
        hint: 'Reason for cancelling',
        confirmLabel: 'Continue',
        required: true,
        maxLength: 500,
      );
      if (!mounted) return;
      if (reason == null || reason.trim().isEmpty) return;
    }

    var confirmed = await showConfirmDialog(
      context,
      title: next.confirmTitle(order.code),
      message: cancelling ? '${next.confirmMessage}\n\nReason: ${reason!.trim()}' : next.confirmMessage,
      confirmLabel: next.actionLabel,
      cancelLabel: cancelling ? 'Keep order' : 'Not now',
      destructive: cancelling,
    );
    if (!mounted) return;
    if (!confirmed) return;

    var result = await cubit.moveTo(next, cancelReason: reason);
    if (!mounted) return;
    result.fold(
      (error) => showAdminMessage(context, error, isError: true),
      (updated) => showAdminMessage(context, next.successMessage(updated.code)),
    );
  }
}

// ----------------------------------------------------------------- Sections

class _SummarySection extends StatelessWidget {
  final AdminOrderEntity order;
  const _SummarySection({required this.order});

  /// Orders created by the app have no `status` (and usually no `code`)
  /// until an admin or the backend first updates them.
  String _unsavedStatusNote() {
    var note = 'No status has been saved for this order yet, so it is shown as '
      '${order.stage.label.toLowerCase()}.';
    if (order.code == OrderStageFlow.codeFromOrderId(order.orderId)) {
      note += ' The code is derived from the order ID (its first 8 characters) and is '
        'saved with the first status update.';
    }
    return note;
  }

  @override
  Widget build(BuildContext context) {
    var palette = context.palette;
    return AdminSection(
      title: 'Summary',
      trailing: OrderStageChip(stage: order.stage),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AdminInfoRow(label: 'Order code', value: '#${order.code}'),
          AdminInfoRow(label: 'Order ID', value: order.orderId),
          AdminInfoRow(label: 'Placed on', value: order.createdLabel),
          AdminInfoRow(
            label: 'Last updated',
            value: order.updatedAt == null ? 'Not updated since checkout' : AdminFormat.dateTime(order.updatedAt),
          ),
          AdminInfoRow(
            label: 'Items',
            value: '${AdminFormat.plural(order.itemCount, 'item')} · '
              '${AdminFormat.plural(order.unitCount, 'unit')}',
          ),
          if (!order.hasStoredStatus) ...[
            const SizedBox(height: 8),
            AdminNotice(
              icon: Icons.info_outline_rounded,
              color: palette.info,
              message: _unsavedStatusNote(),
            ),
          ],
          if (order.totalMismatch) ...[
            const SizedBox(height: 8),
            AdminNotice(
              icon: Icons.warning_amber_rounded,
              color: palette.warning,
              message: 'The recorded total does not match the items. See Totals before fulfilling.',
            ),
          ],
          if (order.priceAudit?.matches == false) ...[
            const SizedBox(height: 8),
            AdminNotice(
              icon: Icons.warning_amber_rounded,
              color: palette.warning,
              message: 'The server price check found issues. See Totals before fulfilling.',
            ),
          ],
        ],
      ),
    );
  }
}

class _CancellationSection extends StatelessWidget {
  final AdminOrderEntity order;
  const _CancellationSection({required this.order});

  @override
  Widget build(BuildContext context) {
    var palette = context.palette;
    DateTime ? cancelledAt;
    for (var entry in order.timeline) {
      if (entry.done && OrderStageFlow.stageForTitle(entry.title) == OrderStage.cancelled) {
        cancelledAt = entry.createdDate.toDate();
      }
    }
    var reason = order.cancelReason?.trim() ?? '';

    return AdminSection(
      title: 'Cancellation',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (cancelledAt != null) AdminInfoRow(label: 'Cancelled on', value: AdminFormat.dateTime(cancelledAt)),
          const SizedBox(height: 6),
          Text('Reason', style: TextStyle(color: palette.textMuted)),
          const SizedBox(height: 4),
          SelectableText(
            reason.isEmpty ? 'No reason recorded.' : reason,
            style: TextStyle(color: reason.isEmpty ? palette.textMuted : palette.textPrimary, height: 1.4),
          ),
        ],
      ),
    );
  }
}

class _StatusActionsSection extends StatelessWidget {
  final AdminOrderDetailState state;
  final ValueChanged<OrderStage> onSelect;

  const _StatusActionsSection({required this.state, required this.onSelect});

  @override
  Widget build(BuildContext context) {
    var palette = context.palette;
    var order = state.order;
    var next = OrderStageFlow.allowedNext(order.stage);

    return AdminSection(
      title: 'Update status',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.visibility_outlined, size: 18, color: palette.textMuted),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Status changes are visible to the customer in My Orders, on the order\'s status timeline.',
                  style: TextStyle(color: palette.textMuted, fontSize: 13),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (next.isEmpty)
            Text(
              order.stage == OrderStage.cancelled
                ? 'This order was cancelled. Its status can no longer change.'
                : 'This order was delivered. Its status can no longer change.',
              style: TextStyle(color: palette.textPrimary),
            )
          else
            LayoutBuilder(
              builder: (context, constraints) {
                var buttons = [
                  for (var stage in next)
                    _StageButton(
                      stage: stage,
                      loading: state.updatingTo == stage,
                      onPressed: state.isUpdating ? null : () => onSelect(stage),
                    ),
                ];
                if (constraints.maxWidth >= 480) {
                  return Wrap(spacing: 8, runSpacing: 8, children: buttons);
                }
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (var i = 0; i < buttons.length; i++) ...[
                      if (i > 0) const SizedBox(height: 8),
                      buttons[i],
                    ],
                  ],
                );
              },
            ),
        ],
      ),
    );
  }
}

class _StageButton extends StatelessWidget {
  final OrderStage stage;
  final bool loading;
  final VoidCallback ? onPressed;

  const _StageButton({required this.stage, required this.loading, required this.onPressed});

  @override
  Widget build(BuildContext context) {
    var palette = context.palette;
    var destructive = stage == OrderStage.cancelled;
    Widget icon = Icon(stage.actionIcon, size: 18);
    if (loading) {
      icon = SizedBox(
        width: 18,
        height: 18,
        child: CircularProgressIndicator(strokeWidth: 2, color: palette.textMuted),
      );
    }
    var label = Text(loading ? 'Saving…' : stage.actionLabel);

    if (destructive) {
      return OutlinedButton.icon(
        style: OutlinedButton.styleFrom(
          foregroundColor: palette.danger,
          side: BorderSide(color: onPressed == null ? palette.border : palette.danger),
          minimumSize: const Size(0, 44),
        ),
        onPressed: onPressed,
        icon: icon,
        label: label,
      );
    }
    return FilledButton.icon(
      style: FilledButton.styleFrom(minimumSize: const Size(0, 44)),
      onPressed: onPressed,
      icon: icon,
      label: label,
    );
  }
}

class _ItemsSection extends StatelessWidget {
  final AdminOrderEntity order;
  const _ItemsSection({required this.order});

  @override
  Widget build(BuildContext context) {
    var palette = context.palette;
    var products = order.products;
    return AdminSection(
      title: 'Items',
      trailing: Text(
        AdminFormat.plural(products.length, 'item'),
        style: TextStyle(color: palette.textMuted, fontSize: 13),
      ),
      child: products.isEmpty
        ? Text('This order has no items recorded.', style: TextStyle(color: palette.textMuted))
        : Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < products.length; i++) ...[
                if (i > 0) const Padding(
                  padding: EdgeInsets.symmetric(vertical: 12),
                  child: Divider(),
                ),
                AdminOrderLineItem(item: products[i]),
              ],
            ],
          ),
    );
  }
}

class _TotalsSection extends StatelessWidget {
  final AdminOrderEntity order;
  final PriceCheckStatus priceCheck;
  const _TotalsSection({required this.order, required this.priceCheck});

  @override
  Widget build(BuildContext context) {
    var palette = context.palette;
    var difference = order.recordedTotal - order.itemsSubtotal;
    return AdminSection(
      title: 'Totals',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AdminInfoRow(label: 'Items subtotal', value: AdminFormat.currency(order.itemsSubtotal)),
          AdminInfoRow(label: 'Recorded order total', value: AdminFormat.currency(order.recordedTotal)),
          AdminInfoRow(label: 'Shipping', value: AdminFormat.currency(order.shippingFee)),
          if (order.codCharge > 0)
            AdminInfoRow(label: 'Cash on delivery charge', value: AdminFormat.currency(order.codCharge)),
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 6),
            child: Divider(),
          ),
          AdminInfoRow(label: 'Grand total', value: AdminFormat.currency(order.grandTotal), emphasize: true),
          const SizedBox(height: 8),
          Text(
            'Items subtotal adds up the line totals. The recorded total is the amount saved at '
            'checkout (items only). Shipping and the cash on delivery charge are stored with the '
            'order; orders placed before that show the old flat shipping rate.',
            style: TextStyle(color: palette.textMuted, fontSize: 12, height: 1.4),
          ),
          if (order.totalMismatch) ...[
            const SizedBox(height: 12),
            AdminNotice(
              icon: Icons.warning_amber_rounded,
              color: palette.warning,
              title: 'Totals do not match',
              message: 'The recorded order total (${AdminFormat.currency(order.recordedTotal)}) is '
                '${AdminFormat.currency(difference.abs())} ${difference > 0 ? 'more' : 'less'} than the '
                'sum of its items (${AdminFormat.currency(order.itemsSubtotal)}). The order may have been '
                'changed after checkout; check it before fulfilling.',
            ),
          ],
          const SizedBox(height: 12),
          _PriceCheckNote(order: order, status: priceCheck),
        ],
      ),
    );
  }
}

/// The server's price check of the order against the catalog (written by
/// the onOrderCreated Cloud Function), or why there is none.
class _PriceCheckNote extends StatelessWidget {
  static const _maxIssues = 8;

  final AdminOrderEntity order;
  final PriceCheckStatus status;

  const _PriceCheckNote({required this.order, required this.status});

  @override
  Widget build(BuildContext context) {
    var palette = context.palette;
    switch (status) {
      case PriceCheckStatus.loading:
        return AdminNotice(
          icon: Icons.hourglass_top_rounded,
          color: palette.textMuted,
          message: 'Loading the server price check…',
        );
      case PriceCheckStatus.notLoaded:
        return AdminNotice(
          icon: Icons.cloud_off_outlined,
          color: palette.textMuted,
          message: 'The server price check could not be loaded. Reload the order to try again.',
        );
      case PriceCheckStatus.loaded:
        break;
    }

    var audit = order.priceAudit;
    if (audit == null) {
      return AdminNotice(
        icon: Icons.info_outline_rounded,
        color: palette.textMuted,
        message: 'No server price check yet. It runs when the admin Cloud Functions are deployed; '
          'until then the recorded total is reported by the customer app.',
      );
    }

    var checkedAt = audit.checkedAt;
    if (audit.matches) {
      return AdminNotice(
        icon: Icons.verified_outlined,
        color: palette.success,
        message: checkedAt == null
          ? 'Server price check: matches the catalog'
          : 'Server price check: matches the catalog (checked ${AdminFormat.dateTime(checkedAt)})',
      );
    }

    var issues = audit.issues;
    var expected = audit.expectedSubtotal;
    var hidden = issues.length - _maxIssues;
    var lines = [
      if (issues.isEmpty) 'The recorded prices do not match the catalog.',
      for (var issue in issues.take(_maxIssues)) '• ${issue.describe(order)}',
      if (hidden > 0) '• …and ${AdminFormat.plural(hidden, 'more finding')}.',
      expected == null
        ? 'The server could not work out the expected subtotal because some items could not be priced.'
        : 'Expected subtotal from the catalog: ${AdminFormat.currency(expected)} '
          '(recorded total ${AdminFormat.currency(order.recordedTotal)}).',
      checkedAt == null
        ? 'Review the order before fulfilling it.'
        : 'Checked ${AdminFormat.dateTime(checkedAt)}. Review the order before fulfilling it.',
    ];
    return AdminNotice(
      icon: Icons.warning_amber_rounded,
      color: palette.warning,
      title: 'Server price check found issues',
      message: lines.join('\n'),
    );
  }
}

class _CustomerSection extends StatelessWidget {
  final AdminOrderEntity order;
  const _CustomerSection({required this.order});

  @override
  Widget build(BuildContext context) {
    var palette = context.palette;
    var deleted = order.isCustomerDeleted;
    var name = order.customerName?.trim() ?? '';
    var email = order.customerEmail?.trim() ?? '';
    return AdminSection(
      title: 'Customer',
      trailing: deleted ? StatusPill(label: 'Deleted', color: palette.textMuted) : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AdminInfoRow(label: 'Name', value: deleted ? 'Deleted customer' : (name.isEmpty ? '—' : name)),
          AdminInfoRow(label: 'Email', value: email.isEmpty ? '—' : email),
          AdminInfoRow(label: 'User ID', value: order.userId),
          if (deleted) ...[
            const SizedBox(height: 8),
            Text(
              'This customer\'s profile no longer exists. The order is kept as a business record.',
              style: TextStyle(color: palette.textMuted, fontSize: 12, height: 1.4),
            ),
          ],
        ],
      ),
    );
  }
}

class _ShippingSection extends StatelessWidget {
  final AdminOrderEntity order;
  const _ShippingSection({required this.order});

  @override
  Widget build(BuildContext context) {
    var palette = context.palette;
    var address = order.shippingAddress.trim();
    return AdminSection(
      title: 'Shipping address',
      child: SelectableText(
        address.isEmpty ? 'No shipping address recorded.' : address,
        style: TextStyle(
          color: address.isEmpty ? palette.textMuted : palette.textPrimary,
          height: 1.4,
        ),
      ),
    );
  }
}

class _PaymentNote extends StatelessWidget {
  const _PaymentNote();

  @override
  Widget build(BuildContext context) {
    return AdminNotice(
      icon: Icons.account_balance_wallet_outlined,
      color: context.palette.info,
      message: _paymentNote,
    );
  }
}

class _TimelineSection extends StatelessWidget {
  final AdminOrderEntity order;
  const _TimelineSection({required this.order});

  @override
  Widget build(BuildContext context) {
    return AdminSection(
      title: 'Status timeline',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'What the customer sees in My Orders.',
            style: TextStyle(color: context.palette.textMuted, fontSize: 13),
          ),
          const SizedBox(height: 14),
          AdminOrderTimeline(timeline: order.timeline),
        ],
      ),
    );
  }
}
