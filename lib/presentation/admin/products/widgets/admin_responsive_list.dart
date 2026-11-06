import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Always-scrollable list (works with RefreshIndicator) that shows full-width
/// [header] widgets and then lays the items out in one column on phones and
/// up to [maxColumns] columns on wider screens. Items in a row share the
/// tallest item's height, so item widgets must not use LayoutBuilder.
class AdminResponsiveList extends StatelessWidget {
  final List<Widget> header;
  final int itemCount;
  final IndexedWidgetBuilder itemBuilder;

  /// Shown below the header when there are no items.
  final Widget ? empty;
  final double minItemWidth;
  final int maxColumns;
  final double maxContentWidth;
  final double spacing;
  final EdgeInsets padding;

  const AdminResponsiveList({
    required this.itemCount,
    required this.itemBuilder,
    this.header = const [],
    this.empty,
    this.minItemWidth = 380,
    this.maxColumns = 3,
    this.maxContentWidth = 1400,
    this.spacing = 12,
    this.padding = const EdgeInsets.fromLTRB(16, 16, 16, 24),
    super.key
  });

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        var side = math.max(0.0, (constraints.maxWidth - maxContentWidth) / 2);
        var contentWidth = math.min(constraints.maxWidth, maxContentWidth) - padding.horizontal;
        var columns = ((contentWidth + spacing) / (minItemWidth + spacing)).floor().clamp(1, maxColumns);
        var rows = (itemCount / columns).ceil();
        var showEmpty = itemCount == 0 && empty != null;

        return ListView.builder(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: EdgeInsets.fromLTRB(
            side + padding.left,
            padding.top,
            side + padding.right,
            padding.bottom,
          ),
          itemCount: header.length + (showEmpty ? 1 : rows),
          itemBuilder: (context, index) {
            if (index < header.length) return header[index];
            if (showEmpty) return empty!;
            var row = index - header.length;
            if (columns == 1) {
              return Padding(
                padding: EdgeInsets.only(bottom: spacing),
                child: itemBuilder(context, row),
              );
            }
            var cells = <Widget>[];
            for (var column = 0; column < columns; column++) {
              var item = row * columns + column;
              if (column > 0) cells.add(SizedBox(width: spacing));
              cells.add(Expanded(
                child: item < itemCount ? itemBuilder(context, item) : const SizedBox.shrink(),
              ));
            }
            return Padding(
              padding: EdgeInsets.only(bottom: spacing),
              child: IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: cells,
                ),
              ),
            );
          },
        );
      },
    );
  }
}

/// Keeps a tab's scroll position when switching tabs in a TabBarView.
class KeepAlivePage extends StatefulWidget {
  final Widget child;

  const KeepAlivePage({required this.child, super.key});

  @override
  State<KeepAlivePage> createState() => _KeepAlivePageState();
}

class _KeepAlivePageState extends State<KeepAlivePage> with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return widget.child;
  }
}
