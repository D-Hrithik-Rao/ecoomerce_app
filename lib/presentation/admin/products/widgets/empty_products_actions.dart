import 'package:flutter/material.dart';

/// "Add product" and, when [onImport] is set, "Bulk upload" for the empty
/// catalog and inventory tabs.
class EmptyProductsActions extends StatelessWidget {
  final VoidCallback onAdd;
  final VoidCallback ? onImport;

  const EmptyProductsActions({
    required this.onAdd,
    this.onImport,
    super.key
  });

  @override
  Widget build(BuildContext context) {
    return Wrap(
      alignment: WrapAlignment.center,
      spacing: 12,
      runSpacing: 8,
      children: [
        FilledButton.icon(
          onPressed: onAdd,
          icon: const Icon(Icons.add_rounded),
          label: const Text('Add product'),
        ),
        if (onImport != null)
          OutlinedButton.icon(
            onPressed: onImport,
            icon: const Icon(Icons.upload_file_rounded),
            label: const Text('Bulk upload'),
          ),
      ],
    );
  }
}
