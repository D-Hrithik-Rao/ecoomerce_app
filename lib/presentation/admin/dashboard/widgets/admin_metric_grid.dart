import 'package:flutter/material.dart';

/// Lays [children] out in rows of [columns] equal-width cells. Cells in a row
/// share the tallest cell's height, so cards never clip their captions.
class AdminMetricGrid extends StatelessWidget {
  final List<Widget> children;
  final int columns;
  final double spacing;

  const AdminMetricGrid({
    required this.children,
    required this.columns,
    this.spacing = 12,
    super.key
  });

  @override
  Widget build(BuildContext context) {
    var perRow = columns < 1 ? 1 : columns;
    var rows = <Widget>[];
    for (var start = 0; start < children.length; start += perRow) {
      if (rows.isNotEmpty) rows.add(SizedBox(height: spacing));
      rows.add(
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < perRow; i++) ...[
                if (i > 0) SizedBox(width: spacing),
                Expanded(
                  child: start + i < children.length ? children[start + i] : const SizedBox.shrink(),
                ),
              ],
            ],
          ),
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: rows,
    );
  }
}
