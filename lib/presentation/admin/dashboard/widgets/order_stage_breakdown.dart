import 'package:babli_fashion/core/configs/theme/theme_extensions.dart';
import 'package:babli_fashion/domain/admin/entities/dashboard_stats.dart';
import 'package:babli_fashion/domain/order/entities/order_stage.dart';
import 'package:babli_fashion/presentation/admin/helpers/admin_format.dart';
import 'package:babli_fashion/presentation/admin/widgets/admin_cards.dart';
import 'package:babli_fashion/presentation/admin/widgets/status_chips.dart';
import 'package:flutter/material.dart';

/// Number of orders in each stage with a proportional bar, colored like the
/// order status chips. Tapping a stage calls [onSelect].
class OrderStageBreakdown extends StatelessWidget {
  /// Height of the compact "View all" buttons (Material's 40 px minimum with
  /// compact density) trailing the titles of the overview sections beside
  /// this one. The order count gets the same height, so the titles line up
  /// when the sections sit side by side.
  static const _trailingHeight = 32.0;

  final DashboardStatsEntity stats;
  final ValueChanged<OrderStage> ? onSelect;

  const OrderStageBreakdown({
    required this.stats,
    this.onSelect,
    super.key
  });

  @override
  Widget build(BuildContext context) {
    var palette = context.palette;
    var counted = OrderStage.values.fold(0, (sum, stage) => sum + stats.countFor(stage));
    return AdminSection(
      title: 'Orders by status',
      trailing: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: _trailingHeight),
        child: Center(
          widthFactor: 1,
          child: Text(
            AdminFormat.plural(stats.totalOrders, 'order'),
            style: TextStyle(color: palette.textMuted, fontSize: 13),
          ),
        ),
      ),
      child: counted == 0
        ? Text('No orders yet.', style: TextStyle(color: palette.textMuted))
        : Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var stage in OrderStage.values)
                _StageRow(
                  stage: stage,
                  count: stats.countFor(stage),
                  total: counted,
                  onTap: onSelect == null ? null : () => onSelect!(stage),
                ),
            ],
          ),
    );
  }
}

class _StageRow extends StatelessWidget {
  final OrderStage stage;
  final int count;
  final int total;
  final VoidCallback ? onTap;

  const _StageRow({
    required this.stage,
    required this.count,
    required this.total,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    var palette = context.palette;
    var color = orderStageColor(context, stage);
    var fraction = total == 0 ? 0.0 : count / total;
    var percent = (fraction * 100).round();

    return Semantics(
      button: onTap != null,
      label: '${stage.label}: ${AdminFormat.plural(count, 'order')}, $percent percent',
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Container(
                    width: 10,
                    height: 10,
                    decoration: BoxDecoration(
                      color: color,
                      shape: BoxShape.circle,
                      border: Border.all(color: palette.outlineStrong, width: 0.5),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(stage.label, style: TextStyle(color: palette.textPrimary)),
                  ),
                  Text(
                    '$count',
                    style: TextStyle(color: palette.textPrimary, fontWeight: FontWeight.w700),
                  ),
                  SizedBox(
                    width: 48,
                    child: Text(
                      '$percent%',
                      textAlign: TextAlign.end,
                      style: TextStyle(color: palette.textMuted, fontSize: 12),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: Container(
                  height: 6,
                  color: palette.border,
                  alignment: Alignment.centerLeft,
                  child: FractionallySizedBox(
                    widthFactor: fraction.clamp(0.0, 1.0),
                    heightFactor: 1,
                    child: ColoredBox(color: color),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
