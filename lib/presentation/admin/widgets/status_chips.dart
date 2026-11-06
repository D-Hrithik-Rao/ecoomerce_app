import 'package:babli_fashion/core/configs/theme/theme_extensions.dart';
import 'package:babli_fashion/domain/auth/entity/account_status.dart';
import 'package:babli_fashion/domain/order/entities/order_stage.dart';
import 'package:flutter/material.dart';

/// Small status label: a colored dot and tint carry the status, the text uses
/// the primary text color so it stays readable (WCAG AA) in both themes.
class StatusPill extends StatelessWidget {
  final String label;
  final Color color;

  const StatusPill({
    required this.label,
    required this.color,
    super.key
  });

  @override
  Widget build(BuildContext context) {
    var palette = context.palette;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: context.isDarkMode ? 0.22 : 0.14),
        borderRadius: BorderRadius.circular(100),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 6),
          Text(
            label,
            style: TextStyle(
              color: palette.textPrimary,
              fontSize: 12,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

Color orderStageColor(BuildContext context, OrderStage stage) {
  var palette = context.palette;
  switch (stage) {
    case OrderStage.placed:
      return palette.info;
    case OrderStage.confirmed:
      return context.palette.primary;
    case OrderStage.shipped:
      return palette.warning;
    case OrderStage.delivered:
      return palette.success;
    case OrderStage.cancelled:
      return palette.danger;
  }
}

Color accountStatusColor(BuildContext context, AccountStatus status) {
  var palette = context.palette;
  switch (status) {
    case AccountStatus.active:
      return palette.success;
    case AccountStatus.restricted:
      return palette.warning;
    case AccountStatus.disabled:
      return palette.danger;
    case AccountStatus.deleted:
      return palette.textMuted;
  }
}

class OrderStageChip extends StatelessWidget {
  final OrderStage stage;
  const OrderStageChip({required this.stage, super.key});

  @override
  Widget build(BuildContext context) {
    return StatusPill(label: stage.label, color: orderStageColor(context, stage));
  }
}

class AccountStatusChip extends StatelessWidget {
  final AccountStatus status;
  const AccountStatusChip({required this.status, super.key});

  @override
  Widget build(BuildContext context) {
    return StatusPill(label: status.label, color: accountStatusColor(context, status));
  }
}
