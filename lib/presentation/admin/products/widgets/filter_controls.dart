import 'package:babli_fashion/core/configs/theme/theme_extensions.dart';
import 'package:flutter/material.dart';

/// Search box for admin lists. The parent rebuilds on [onChanged], which
/// also updates the clear button.
class AdminSearchField extends StatelessWidget {
  final TextEditingController controller;
  final String hint;
  final ValueChanged<String> onChanged;

  const AdminSearchField({
    required this.controller,
    required this.hint,
    required this.onChanged,
    super.key
  });

  @override
  Widget build(BuildContext context) {
    var palette = context.palette;
    return TextField(
      controller: controller,
      onChanged: onChanged,
      textInputAction: TextInputAction.search,
      style: TextStyle(color: palette.textPrimary),
      decoration: InputDecoration(
        hintText: hint,
        isDense: true,
        prefixIcon: Icon(Icons.search_rounded, color: palette.iconMuted),
        suffixIcon: controller.text.isEmpty
          ? null
          : IconButton(
              tooltip: 'Clear search',
              icon: Icon(Icons.close_rounded, color: palette.iconMuted),
              onPressed: () {
                controller.clear();
                onChanged('');
              },
            ),
      ),
    );
  }
}

class FilterOption<T> {
  final T value;
  final String label;

  const FilterOption(this.value, this.label);
}

/// Compact "Label: Value ▾" chip that opens a menu of options. Highlighted
/// while a non-default value is selected.
class FilterMenuChip<T> extends StatelessWidget {
  final String label;
  final T value;
  final T defaultValue;
  final List<FilterOption<T>> options;
  final ValueChanged<T> onSelected;

  const FilterMenuChip({
    required this.label,
    required this.value,
    required this.defaultValue,
    required this.options,
    required this.onSelected,
    super.key
  });

  @override
  Widget build(BuildContext context) {
    var palette = context.palette;
    var active = value != defaultValue;
    var selected = options.where((option) => option.value == value);
    var valueLabel = selected.isEmpty ? '' : selected.first.label;

    return PopupMenuButton<T>(
      tooltip: 'Filter by ${label.toLowerCase()}',
      position: PopupMenuPosition.under,
      onSelected: onSelected,
      itemBuilder: (context) => [
        for (var option in options)
          CheckedPopupMenuItem<T>(
            value: option.value,
            checked: option.value == value,
            child: Text(option.label, maxLines: 2, overflow: TextOverflow.ellipsis),
          ),
      ],
      child: Container(
        padding: const EdgeInsets.fromLTRB(12, 7, 6, 7),
        decoration: BoxDecoration(
          color: active
            ? palette.primary.withValues(alpha: context.isDarkMode ? 0.45 : 0.16)
            : palette.secondBackground,
          borderRadius: BorderRadius.circular(100),
          border: Border.all(color: active ? palette.primary : palette.border),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 200),
              child: Text(
                '$label: $valueLabel',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: palette.textEmphasis,
                  fontSize: 13,
                  fontWeight: active ? FontWeight.w700 : FontWeight.w400,
                ),
              ),
            ),
            Icon(Icons.arrow_drop_down_rounded, color: palette.icon),
          ],
        ),
      ),
    );
  }
}

/// "12 of 40 products" line with an optional "Clear filters" button.
class ResultCountRow extends StatelessWidget {
  final String text;
  final VoidCallback ? onClear;

  const ResultCountRow({required this.text, this.onClear, super.key});

  @override
  Widget build(BuildContext context) {
    var palette = context.palette;
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 40),
      child: Row(
        children: [
          Expanded(
            child: Text(
              text,
              style: TextStyle(color: palette.textMuted, fontSize: 13),
            ),
          ),
          if (onClear != null)
            TextButton.icon(
              onPressed: onClear,
              icon: const Icon(Icons.filter_alt_off_outlined, size: 18),
              label: const Text('Clear filters'),
            ),
        ],
      ),
    );
  }
}
