import 'package:babli_fashion/core/configs/theme/theme_extensions.dart';
import 'package:babli_fashion/domain/order/entities/order_stage.dart';
import 'package:babli_fashion/domain/order/entities/order_status.dart';
import 'package:babli_fashion/domain/order/order_stage_flow.dart';
import 'package:babli_fashion/presentation/admin/helpers/admin_format.dart';
import 'package:flutter/material.dart';

/// The customer-visible `orderStatus` timeline, oldest step first. Reached
/// steps use the brand color (a cancellation uses the danger color), pending
/// steps use the same hollow dot as the customer's order screen.
class AdminOrderTimeline extends StatelessWidget {
  final List<OrderStatusEntity> timeline;
  const AdminOrderTimeline({required this.timeline, super.key});

  @override
  Widget build(BuildContext context) {
    if (timeline.isEmpty) {
      return Text(
        'No status history yet. The first status update creates the timeline the customer sees.',
        style: TextStyle(color: context.palette.textMuted),
      );
    }
    return Column(
      children: [
        for (var i = 0; i < timeline.length; i++)
          _TimelineStep(
            entry: timeline[i],
            isLast: i == timeline.length - 1,
            nextDone: i < timeline.length - 1 && timeline[i + 1].done,
          ),
      ],
    );
  }
}

class _TimelineStep extends StatelessWidget {
  final OrderStatusEntity entry;
  final bool isLast;
  final bool nextDone;

  const _TimelineStep({
    required this.entry,
    required this.isLast,
    required this.nextDone,
  });

  @override
  Widget build(BuildContext context) {
    var palette = context.palette;
    var cancelled = OrderStageFlow.stageForTitle(entry.title) == OrderStage.cancelled;
    var fill = !entry.done
      ? palette.statusPending
      : (cancelled ? palette.danger : palette.primary);
    var mark = cancelled ? Icons.close_rounded : Icons.check_rounded;
    var markColor = cancelled ? palette.onDanger : palette.onPrimary;
    var date = entry.done ? AdminFormat.dateTime(entry.createdDate.toDate()) : 'Pending';

    return Semantics(
      label: '${entry.title}, ${entry.done ? 'reached $date' : 'pending'}',
      excludeSemantics: true,
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              width: 24,
              child: Column(
                children: [
                  Container(
                    width: 24,
                    height: 24,
                    decoration: BoxDecoration(
                      color: fill,
                      shape: BoxShape.circle,
                      // Keeps the white pending dot visible on light cards;
                      // outlineStrong is transparent in dark.
                      border: entry.done ? null : Border.all(color: palette.outlineStrong, width: 1.5),
                    ),
                    child: entry.done ? Icon(mark, size: 16, color: markColor) : null,
                  ),
                  if (!isLast)
                    Expanded(
                      child: Container(
                        width: 2,
                        margin: const EdgeInsets.symmetric(vertical: 2),
                        color: entry.done && nextDone ? palette.primary : palette.border,
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Padding(
                padding: EdgeInsets.only(top: 2, bottom: isLast ? 0 : 18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      entry.title,
                      style: TextStyle(
                        color: entry.done ? palette.textEmphasis : palette.textMuted,
                        fontWeight: entry.done ? FontWeight.w700 : FontWeight.w500,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(date, style: TextStyle(color: palette.textMuted, fontSize: 12)),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
