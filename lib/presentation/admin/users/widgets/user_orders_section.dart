import 'package:babli_fashion/core/configs/theme/theme_extensions.dart';
import 'package:babli_fashion/domain/admin/entities/admin_order.dart';
import 'package:babli_fashion/presentation/admin/helpers/admin_format.dart';
import 'package:babli_fashion/presentation/admin/orders/helpers/order_display.dart';
import 'package:babli_fashion/presentation/admin/widgets/admin_cards.dart';
import 'package:babli_fashion/presentation/admin/widgets/status_chips.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../bloc/admin_user_orders_cubit.dart';
import '../bloc/admin_user_orders_state.dart';

/// The user's orders (code, date, recorded total and status). Needs an
/// [AdminUserOrdersCubit] above it.
class UserOrdersSection extends StatefulWidget {
  final ValueChanged<AdminOrderEntity> onOpen;
  final VoidCallback onRetry;

  const UserOrdersSection({
    required this.onOpen,
    required this.onRetry,
    super.key
  });

  @override
  State<UserOrdersSection> createState() => _UserOrdersSectionState();
}

class _UserOrdersSectionState extends State<UserOrdersSection> {
  /// Orders shown before "Show all".
  static const _initialCount = 10;
  bool _showAll = false;

  @override
  Widget build(BuildContext context) {
    var palette = context.palette;
    return BlocBuilder<AdminUserOrdersCubit, AdminUserOrdersState>(
      builder: (context, state) {
        Widget ? trailing;
        Widget child;
        if (state is AdminUserOrdersLoaded) {
          trailing = Text(
            AdminFormat.plural(state.orders.length, 'order'),
            style: TextStyle(color: palette.textMuted, fontSize: 13),
          );
          child = state.orders.isEmpty ? const _NoOrders() : _list(state.orders);
        } else if (state is AdminUserOrdersFailure) {
          child = _error(state.errorMessage);
        } else {
          child = Padding(
            padding: const EdgeInsets.symmetric(vertical: 24),
            child: Center(
              child: Semantics(
                label: 'Loading orders',
                child: SizedBox(
                  width: 28,
                  height: 28,
                  child: CircularProgressIndicator(strokeWidth: 2.5, color: palette.primary),
                ),
              ),
            ),
          );
        }
        return AdminSection(title: 'Order history', trailing: trailing, child: child);
      },
    );
  }

  Widget _list(List<AdminOrderEntity> orders) {
    var palette = context.palette;
    var visible = _showAll || orders.length <= _initialCount ? orders : orders.take(_initialCount).toList();
    var hidden = orders.length - visible.length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Tap an order to see its details or update its status.',
          style: TextStyle(color: palette.textMuted, fontSize: 13),
        ),
        const SizedBox(height: 4),
        for (var i = 0; i < visible.length; i++) ...[
          if (i > 0) const Divider(),
          UserOrderRow(
            key: ValueKey('${visible[i].userId}/${visible[i].orderId}'),
            order: visible[i],
            onTap: () => widget.onOpen(visible[i]),
          ),
        ],
        if (hidden > 0) ...[
          const Divider(),
          const SizedBox(height: 4),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: () => setState(() => _showAll = true),
              icon: const Icon(Icons.expand_more_rounded),
              label: Text('Show ${AdminFormat.plural(hidden, 'more order')}'),
            ),
          ),
        ],
      ],
    );
  }

  Widget _error(String message) {
    var palette = context.palette;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.error_outline_rounded, size: 20, color: palette.danger),
            const SizedBox(width: 10),
            Expanded(
              child: Text(message, style: TextStyle(color: palette.textPrimary, height: 1.35)),
            ),
          ],
        ),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          onPressed: widget.onRetry,
          icon: const Icon(Icons.refresh_rounded),
          label: const Text('Try again'),
        ),
      ],
    );
  }
}

class _NoOrders extends StatelessWidget {
  const _NoOrders();

  @override
  Widget build(BuildContext context) {
    var palette = context.palette;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Column(
        children: [
          Icon(Icons.receipt_long_outlined, size: 32, color: palette.textMuted),
          const SizedBox(height: 8),
          Text(
            'No orders yet',
            textAlign: TextAlign.center,
            style: TextStyle(color: palette.textPrimary, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 4),
          Text(
            'Orders this person places in the app will appear here.',
            textAlign: TextAlign.center,
            style: TextStyle(color: palette.textMuted, fontSize: 13),
          ),
        ],
      ),
    );
  }
}

/// One order in a user's history: code, date, item count, recorded total
/// and status, with a warning icon when the recorded total does not match
/// the items.
class UserOrderRow extends StatelessWidget {
  final AdminOrderEntity order;
  final VoidCallback ? onTap;

  const UserOrderRow({
    required this.order,
    this.onTap,
    super.key
  });

  @override
  Widget build(BuildContext context) {
    var palette = context.palette;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 4),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          '#${order.code}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: palette.textPrimary,
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      if (order.totalMismatch) ...[
                        const SizedBox(width: 6),
                        Tooltip(
                          message: 'Recorded total does not match the items',
                          child: Icon(
                            Icons.warning_amber_rounded,
                            size: 18,
                            color: palette.warning,
                            semanticLabel: 'Recorded total does not match the items',
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '${order.createdLabel} · ${AdminFormat.plural(order.itemCount, 'item')}',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: palette.textMuted, fontSize: 12),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  // What the courier collects: items + shipping + COD charge.
                  AdminFormat.currency(order.grandTotal),
                  style: TextStyle(
                    color: palette.textPrimary,
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 8),
                OrderStageChip(stage: order.stage),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
