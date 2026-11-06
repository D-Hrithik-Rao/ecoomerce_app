import 'package:babli_fashion/core/configs/theme/theme_extensions.dart';
import 'package:flutter/material.dart';

/// One column of an [AdminDataTable].
class AdminDataColumn<T> {
  final String label;
  final Widget Function(BuildContext context, T row) cell;
  final bool numeric;

  const AdminDataColumn({required this.label, required this.cell, this.numeric = false});
}

/// Desktop data table in a card; scrolls sideways when the columns do not
/// fit. Rows are tappable when [onRowTap] is set.
class AdminDataTable<T> extends StatelessWidget {
  final List<AdminDataColumn<T>> columns;
  final List<T> rows;
  final ValueChanged<T> ? onRowTap;

  const AdminDataTable({required this.columns, required this.rows, this.onRowTap, super.key});

  @override
  Widget build(BuildContext context) {
    var palette = context.palette;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: LayoutBuilder(
        builder: (context, constraints) => SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: ConstrainedBox(
            constraints: BoxConstraints(minWidth: constraints.maxWidth),
            child: DataTable(
              showCheckboxColumn: false,
              headingTextStyle: TextStyle(color: palette.textMuted, fontWeight: FontWeight.w700, fontSize: 13),
              dataTextStyle: TextStyle(color: palette.textPrimary, fontSize: 14),
              dividerThickness: 0.6,
              columns: [
                for (var column in columns) DataColumn(label: Text(column.label), numeric: column.numeric),
              ],
              rows: [
                for (var row in rows)
                  DataRow(
                    onSelectChanged: onRowTap == null ? null : (_) => onRowTap!(row),
                    cells: [for (var column in columns) DataCell(column.cell(context, row))],
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// [AdminDataTable] on wide screens (at least [breakpoint] wide), a list of
/// [cardBuilder] cards on narrow ones.
class AdminResponsiveTable<T> extends StatelessWidget {
  final List<AdminDataColumn<T>> columns;
  final List<T> rows;
  final Widget Function(BuildContext context, T row) cardBuilder;
  final ValueChanged<T> ? onRowTap;
  final double breakpoint;

  const AdminResponsiveTable({
    required this.columns,
    required this.rows,
    required this.cardBuilder,
    this.onRowTap,
    this.breakpoint = 900,
    super.key
  });

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth >= breakpoint) {
          return AdminDataTable<T>(columns: columns, rows: rows, onRowTap: onRowTap);
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var row in rows)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: cardBuilder(context, row),
              ),
          ],
        );
      },
    );
  }
}
