import 'package:babli_fashion/core/configs/theme/theme_extensions.dart';
import 'package:babli_fashion/domain/order/entities/order_stage.dart';
import 'package:babli_fashion/presentation/admin/helpers/admin_format.dart';
import 'package:babli_fashion/presentation/admin/widgets/status_chips.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../bloc/admin_order_filter.dart';
import '../bloc/admin_orders_cubit.dart';
import '../bloc/admin_orders_state.dart';

/// Search field, status chips (with the number of matching orders), date
/// range and result count above the admin orders list.
class AdminOrderFiltersBar extends StatelessWidget {
  final AdminOrdersLoaded state;
  final TextEditingController searchController;

  const AdminOrderFiltersBar({
    required this.state,
    required this.searchController,
    super.key
  });

  @override
  Widget build(BuildContext context) {
    var palette = context.palette;
    var cubit = context.read<AdminOrdersCubit>();
    var filter = state.filter;

    var total = state.orders.length;
    var shown = state.visibleOrders.length;
    var countLabel = filter.isActive
      ? '$shown of ${AdminFormat.plural(total, 'order')}'
      : AdminFormat.plural(total, 'order');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: Row(
            children: [
              Expanded(child: _searchField(context, cubit)),
              const SizedBox(width: 8),
              _DateRangeButton(
                active: filter.hasDateRange,
                onPressed: () => pickOrderDateRange(context, filter),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            children: [
              _StatusChip(
                label: 'All',
                count: state.searchMatches,
                selected: !filter.hasStatus,
                onSelected: () => cubit.setStatus(),
              ),
              _StatusChip(
                label: 'Open',
                count: state.openCount,
                selected: filter.openOnly,
                onSelected: () => cubit.setStatus(openOnly: true),
              ),
              for (var stage in OrderStage.values)
                _StatusChip(
                  label: stage.label,
                  count: state.countFor(stage),
                  selected: filter.stage == stage,
                  dotColor: orderStageColor(context, stage),
                  onSelected: () => cubit.setStatus(stage: stage),
                ),
            ],
          ),
        ),
        if (filter.hasDateRange)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Align(
              alignment: Alignment.centerLeft,
              child: InputChip(
                avatar: Icon(Icons.date_range_rounded, size: 18, color: palette.icon),
                label: Text(dateRangeLabel(filter)),
                onPressed: () => pickOrderDateRange(context, filter),
                onDeleted: cubit.clearDateRange,
                deleteIconColor: palette.iconMuted,
                deleteButtonTooltipMessage: 'Clear dates',
              ),
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 8, 0),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 40),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    countLabel,
                    style: TextStyle(color: palette.textMuted, fontSize: 13),
                  ),
                ),
                if (filter.isActive)
                  TextButton(
                    onPressed: () {
                      searchController.clear();
                      cubit.clearFilters();
                    },
                    child: const Text('Clear filters'),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _searchField(BuildContext context, AdminOrdersCubit cubit) {
    var palette = context.palette;
    var radius = BorderRadius.circular(10);
    return TextField(
      controller: searchController,
      onChanged: cubit.search,
      textInputAction: TextInputAction.search,
      cursorColor: palette.primary,
      style: TextStyle(color: palette.textPrimary),
      decoration: InputDecoration(
        hintText: 'Code, order ID, name, email',
        hintStyle: TextStyle(color: palette.hint, fontSize: 14),
        prefixIcon: Icon(Icons.search_rounded, color: palette.iconMuted),
        suffixIcon: searchController.text.isEmpty
          ? null
          : IconButton(
              tooltip: 'Clear search',
              icon: Icon(Icons.close_rounded, color: palette.iconMuted),
              onPressed: () {
                searchController.clear();
                cubit.search('');
              },
            ),
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        border: OutlineInputBorder(borderRadius: radius, borderSide: BorderSide.none),
        enabledBorder: OutlineInputBorder(borderRadius: radius, borderSide: BorderSide.none),
        focusedBorder: OutlineInputBorder(
          borderRadius: radius,
          borderSide: BorderSide(color: palette.primary, width: 1.5),
        ),
      ),
    );
  }
}

/// "12 Oct 2026 – 20 Oct 2026", or a single day.
String dateRangeLabel(AdminOrderFilter filter) {
  var from = filter.from;
  var to = filter.to;
  if (from == null || to == null) return 'Any date';
  if (DateUtils.isSameDay(from, to)) return AdminFormat.date(from);
  return '${AdminFormat.date(from)} – ${AdminFormat.date(to)}';
}

/// Lets the admin choose the order date range and applies it to the list.
Future<void> pickOrderDateRange(BuildContext context, AdminOrderFilter filter) async {
  var cubit = context.read<AdminOrdersCubit>();
  var now = DateTime.now();
  var lastDate = DateTime(now.year, now.month, now.day);
  var firstDate = DateTime(2015);

  DateTimeRange ? initial;
  var from = filter.from;
  var to = filter.to;
  if (from != null && to != null && !from.isBefore(firstDate) && !to.isAfter(lastDate)) {
    initial = DateTimeRange(start: from, end: to);
  }

  var picked = await showDateRangePicker(
    context: context,
    firstDate: firstDate,
    lastDate: lastDate,
    currentDate: now,
    initialDateRange: initial,
    helpText: 'Orders placed between',
    saveText: 'Apply',
    builder: (context, child) => _BrandedPickerTheme(child: child),
  );
  if (picked == null || cubit.isClosed) return;
  cubit.setDateRange(picked.start, picked.end);
}

/// Uses the brand color in the date picker; in the dark theme the
/// ColorScheme keeps Flutter's default primary.
class _BrandedPickerTheme extends StatelessWidget {
  final Widget ? child;
  const _BrandedPickerTheme({required this.child});

  @override
  Widget build(BuildContext context) {
    var palette = context.palette;
    var theme = Theme.of(context);
    return Theme(
      data: theme.copyWith(
        colorScheme: theme.colorScheme.copyWith(
          primary: palette.primary,
          onPrimary: palette.onPrimary,
          secondaryContainer: palette.primary.withValues(alpha: context.isDarkMode ? 0.35 : 0.16),
          onSecondaryContainer: palette.textEmphasis,
          surface: palette.background,
          onSurface: palette.textPrimary,
        ),
      ),
      child: child ?? const SizedBox.shrink(),
    );
  }
}

class _DateRangeButton extends StatelessWidget {
  final bool active;
  final VoidCallback onPressed;

  const _DateRangeButton({required this.active, required this.onPressed});

  @override
  Widget build(BuildContext context) {
    var palette = context.palette;
    var radius = BorderRadius.circular(10);
    return Tooltip(
      message: active ? 'Change dates' : 'Filter by date',
      child: Semantics(
        button: true,
        label: active ? 'Change the order date filter' : 'Filter orders by date',
        child: Material(
          color: active ? palette.primary : palette.secondBackground,
          borderRadius: radius,
          child: InkWell(
            borderRadius: radius,
            onTap: onPressed,
            child: SizedBox(
              width: 48,
              height: 48,
              child: Icon(
                Icons.date_range_rounded,
                color: active ? palette.onPrimary : palette.icon,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _StatusChip extends StatelessWidget {
  final String label;
  final int count;
  final bool selected;
  final VoidCallback onSelected;
  final Color ? dotColor;

  const _StatusChip({
    required this.label,
    required this.count,
    required this.selected,
    required this.onSelected,
    this.dotColor,
  });

  @override
  Widget build(BuildContext context) {
    var palette = context.palette;
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: ChoiceChip(
        selected: selected,
        showCheckmark: false,
        onSelected: (_) => onSelected(),
        avatar: dotColor == null
          ? null
          : Container(
              width: 10,
              height: 10,
              decoration: BoxDecoration(
                color: dotColor,
                shape: BoxShape.circle,
                border: Border.all(color: palette.outlineStrong, width: 0.5),
              ),
            ),
        label: Text(
          '$label · $count',
          style: TextStyle(
            color: palette.textEmphasis,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w400,
          ),
        ),
        tooltip: '$label: ${AdminFormat.plural(count, 'order')}',
      ),
    );
  }
}
