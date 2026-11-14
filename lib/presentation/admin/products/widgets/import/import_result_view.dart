import 'dart:math' as math;

import 'package:babli_fashion/core/configs/theme/theme_extensions.dart';
import 'package:babli_fashion/domain/admin/bulk/product_import.dart';
import 'package:babli_fashion/presentation/admin/widgets/admin_cards.dart';
import 'package:flutter/material.dart';

import '../../bloc/product_import_state.dart';
import '../../helpers/import_display.dart';
import 'import_row_tile.dart';

/// What the import did: created, updated and failed counts, the rows that
/// could not be saved and the rows skipped because of errors in the file,
/// each with the reason.
class ImportResultView extends StatelessWidget {
  final ProductImportFinished state;

  const ImportResultView({required this.state, super.key});

  @override
  Widget build(BuildContext context) {
    var palette = context.palette;
    var result = state.result;
    var plan = state.plan;
    var failed = result.failed;
    // Rows that failed for the same reason, e.g. every row after the
    // connection was lost, share one entry.
    var groups = _FailureGroup.of(result.failures);
    var skipped = plan.rows.where((row) => row.action == ProductImportAction.invalid).toList();
    var notImported = [
      if (skipped.isNotEmpty) '${importRowCount(skipped.length)} with errors',
      if (plan.unchangedCount > 0)
        '${importRowCount(plan.unchangedCount)} with no changes',
    ];
    var success = failed == 0 && skipped.isEmpty;

    String title;
    String message;
    if (failed > 0) {
      // The reasons differ (a lost connection, a row refused by Firebase, ...)
      // and each one says what to do.
      title = 'Import finished with problems';
      var andSkipped = skipped.isEmpty
        ? ''
        : ' and ${importRowCount(skipped.length)} with errors ${skipped.length == 1 ? 'was' : 'were'} skipped';
      message = '${importRowCount(failed)} could not be saved$andSkipped. Check '
        '${groups.length + skipped.length == 1 ? 'the reason' : 'the reasons'} below, then upload the file '
        'again: products that were saved show as "No changes", so nothing is added twice.';
    } else if (skipped.isNotEmpty) {
      var count = skipped.length;
      title = 'Import finished: ${importRowCount(count)} skipped';
      message = '${importRowCount(count)} had errors and ${count == 1 ? 'was' : 'were'} not imported. '
        'Fix ${count == 1 ? 'it' : 'them'} in the file and upload it again: products that were saved show as '
        '"No changes", so nothing is added twice.';
    } else {
      title = 'Import finished';
      message = 'Your catalog is up to date.';
    }

    var summary = <Widget>[
      Center(
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: (success ? palette.success : palette.warning)
              .withValues(alpha: context.isDarkMode ? 0.22 : 0.14),
            shape: BoxShape.circle,
          ),
          child: Icon(
            success ? Icons.check_rounded : Icons.priority_high_rounded,
            size: 32,
            color: palette.textPrimary,
          ),
        ),
      ),
      const SizedBox(height: 16),
      Text(
        title,
        textAlign: TextAlign.center,
        style: TextStyle(
          color: palette.textPrimary,
          fontSize: 20,
          fontWeight: FontWeight.w700,
        ),
      ),
      const SizedBox(height: 8),
      Text(
        message,
        textAlign: TextAlign.center,
        style: TextStyle(color: palette.textMuted, height: 1.35),
      ),
      const SizedBox(height: 20),
      Row(
        children: [
          Expanded(
            child: StatCard(
              label: 'Created',
              value: '${result.created}',
              icon: Icons.add_rounded,
              accent: palette.success,
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: StatCard(
              label: 'Updated',
              value: '${result.updated}',
              icon: Icons.edit_outlined,
              accent: palette.info,
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: StatCard(
              label: 'Failed',
              value: '$failed',
              icon: Icons.close_rounded,
              accent: palette.danger,
            ),
          ),
        ],
      ),
      if (notImported.isNotEmpty) ...[
        const SizedBox(height: 12),
        Text(
          'Not imported: ${notImported.join(' and ')}.',
          textAlign: TextAlign.center,
          style: TextStyle(color: palette.textMuted, fontSize: 13),
        ),
      ],
      if (result.createdCategories.isNotEmpty) ...[
        const SizedBox(height: 8),
        Text(
          'New categories: ${result.createdCategories.values.map((c) => c.title).join(', ')}. '
            'Add their photos in Categories.',
          textAlign: TextAlign.center,
          style: TextStyle(color: palette.textMuted, fontSize: 13),
        ),
      ],
      if (plan.isMapped) ...[
        const SizedBox(height: 8),
        Text(
          state.mappingSaveError == null
            ? 'The column matching is saved: your next file with the same columns is matched the same way.'
            : 'The column matching could not be saved, so you will be asked again next time. '
              '(${state.mappingSaveError})',
          textAlign: TextAlign.center,
          style: TextStyle(color: state.mappingSaveError == null ? palette.textMuted : palette.warning, fontSize: 13),
        ),
      ],
    ];

    // Built as they scroll into view: a file can have hundreds of rows here.
    var entries = <_Entry>[
      if (groups.isNotEmpty) const _Entry.heading('Rows that were not saved'),
      for (var group in groups) _Entry(group.headline, group.message),
      if (skipped.isNotEmpty) const _Entry.heading('Rows that were skipped'),
      for (var row in skipped)
        _Entry(
          importRowHeadline(row.rowNumber, row.sku, row.title),
          row.errors.isEmpty ? 'This row has errors.' : row.errors.first.message,
        ),
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        var side = math.max(16.0, (constraints.maxWidth - 760) / 2);
        return ListView.builder(
          padding: EdgeInsets.fromLTRB(side, 24, side, 24),
          itemCount: summary.length + entries.length,
          itemBuilder: (context, index) {
            if (index < summary.length) return summary[index];
            var entry = entries[index - summary.length];
            var heading = entry.heading;
            if (heading != null) {
              return Padding(
                padding: const EdgeInsets.fromLTRB(4, 16, 4, 8),
                child: Text(
                  heading,
                  style: TextStyle(
                    color: palette.textPrimary,
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              );
            }
            return Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: _EntryCard(entry: entry),
            );
          },
        );
      },
    );
  }
}

/// A section heading, or a row (or rows) with the reason it was not imported.
class _Entry {
  final String ? heading;
  final String headline;
  final String reason;

  const _Entry(this.headline, this.reason) : heading = null;

  const _Entry.heading(String this.heading) : headline = '', reason = '';
}

class _EntryCard extends StatelessWidget {
  final _Entry entry;

  const _EntryCard({required this.entry});

  @override
  Widget build(BuildContext context) {
    var palette = context.palette;
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              entry.headline,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: palette.textPrimary, fontWeight: FontWeight.w700),
            ),
            ImportIssueLine(issue: ProductImportIssue(null, entry.reason), isError: true),
          ],
        ),
      ),
    );
  }
}

/// Rows that could not be saved for the same reason.
class _FailureGroup {
  final String message;
  final List<ProductImportOutcome> outcomes = [];

  _FailureGroup(this.message);

  /// [failures] grouped by their message, in the order of each group's first row.
  static List<_FailureGroup> of(List<ProductImportOutcome> failures) {
    var groups = <String, _FailureGroup>{};
    for (var outcome in failures) {
      var message = outcome.error ?? 'Not saved.';
      groups.putIfAbsent(message, () => _FailureGroup(message)).outcomes.add(outcome);
    }
    return groups.values.toList();
  }

  /// "Row 8 · BF-DRESS-013 · Floral Wrap Midi Dress" for one row,
  /// "Rows 52–101 · 50 rows" for several.
  String get headline {
    if (outcomes.length == 1) {
      var outcome = outcomes.single;
      return importRowHeadline(outcome.rowNumber, outcome.sku, outcome.title);
    }
    var numbers = outcomes.map((outcome) => outcome.rowNumber).toSet().toList()..sort();
    return 'Rows ${_ranges(numbers)} · ${importRowCount(outcomes.length)}';
  }

  /// "3, 7, 12–15" for sorted row numbers, cut short after [max] parts.
  static String _ranges(List<int> numbers, {int max = 6}) {
    var parts = <String>[];
    var start = numbers.first;
    for (var i = 1; i <= numbers.length; i++) {
      if (i < numbers.length && numbers[i] == numbers[i - 1] + 1) continue;
      var end = numbers[i - 1];
      parts.add(start == end ? '$start' : '$start–$end');
      if (i < numbers.length) start = numbers[i];
    }
    return parts.length <= max ? parts.join(', ') : '${parts.take(max).join(', ')}, …';
  }
}
