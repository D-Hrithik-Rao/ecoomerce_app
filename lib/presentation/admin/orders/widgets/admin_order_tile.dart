import 'package:babli_fashion/core/configs/theme/theme_extensions.dart';
import 'package:babli_fashion/domain/admin/entities/admin_order.dart';
import 'package:babli_fashion/presentation/admin/helpers/admin_format.dart';
import 'package:babli_fashion/presentation/admin/widgets/status_chips.dart';
import 'package:flutter/material.dart';

import '../helpers/order_display.dart';

/// One order in admin lists: code, customer, date, item count, recorded
/// total and status, with a warning icon when the recorded total does not
/// match the items. It has no card of its own: wrap it in a `Card` in lists,
/// or place it directly inside an `AdminSection`.
class AdminOrderTile extends StatelessWidget {
  final AdminOrderEntity order;
  final VoidCallback ? onTap;
  final EdgeInsetsGeometry padding;

  /// Also shows the customer's email under the name.
  final bool showEmail;

  const AdminOrderTile({
    required this.order,
    this.onTap,
    this.padding = const EdgeInsets.all(16),
    this.showEmail = false,
    super.key
  });

  @override
  Widget build(BuildContext context) {
    var palette = context.palette;
    var deleted = order.isCustomerDeleted;
    var email = order.customerEmail?.trim() ?? '';
    var mutedStyle = TextStyle(color: palette.textMuted, fontSize: 12);

    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: padding,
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
                    order.customerLabel,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: deleted ? palette.textMuted : palette.textPrimary),
                  ),
                  if (showEmail && email.isNotEmpty && email != order.customerLabel)
                    Text(
                      email,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: mutedStyle,
                    ),
                  const SizedBox(height: 4),
                  Text(
                    '${order.createdLabel} · ${AdminFormat.plural(order.itemCount, 'item')}',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: mutedStyle,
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
