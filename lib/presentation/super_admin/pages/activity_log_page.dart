import 'package:babli_fashion/core/di/locator.dart';
import 'package:babli_fashion/domain/super_admin/entities/records.dart';
import 'package:babli_fashion/domain/super_admin/repository/super_admin_repository.dart';
import 'package:babli_fashion/presentation/admin/widgets/admin_cards.dart';
import 'package:babli_fashion/presentation/admin/widgets/filter_controls.dart';
import 'package:flutter/material.dart';

import '../widgets/audit_list.dart';
import '../widgets/sa_shell.dart';
import '../widgets/sa_ui.dart';

/// PlatformAuditLog: every Super Admin action, newest first.
class ActivityLogPage extends StatefulWidget {
  const ActivityLogPage({super.key});

  @override
  State<ActivityLogPage> createState() => _ActivityLogPageState();
}

class _ActivityLogPageState extends State<ActivityLogPage> {
  late final Stream<List<AuditEntry>> _entries = sl<SuperAdminRepository>().watchPlatformAudit(limit: 300);
  final _search = TextEditingController();
  String _area = '';

  static const _areas = [
    FilterOption('', 'All'),
    FilterOption('business.', 'Businesses'),
    FilterOption('admin', 'Admins and keys'),
    FilterOption('amc.', 'AMC'),
    FilterOption('integration', 'Integrations'),
    FilterOption('store_settings', 'Shipping'),
    FilterOption('platform.', 'Platform settings'),
  ];

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SaPage(
      title: 'Activity log',
      body: StreamView<List<AuditEntry>>(
        stream: _entries,
        builder: (context, all) {
          var q = _search.text.trim().toLowerCase();
          var rows = all.where((e) {
            if (_area.isNotEmpty && !e.action.startsWith(_area)) return false;
            if (q.isEmpty) return true;
            return e.action.toLowerCase().contains(q)
              || e.businessId.toLowerCase().contains(q)
              || e.detailsSummary.toLowerCase().contains(q);
          }).toList();
          return SaPageBody(
            children: [
              AdminSearchField(controller: _search, hint: 'Search action, business or details', onChanged: (_) => setState(() {})),
              const SizedBox(height: 10),
              Align(
                alignment: Alignment.centerLeft,
                child: FilterMenuChip<String>(
                  label: 'Area',
                  value: _area,
                  defaultValue: '',
                  options: _areas,
                  onSelected: (v) => setState(() => _area = v),
                ),
              ),
              ResultCountRow(text: '${rows.length} of ${all.length} entries (latest 300)'),
              AdminSection(title: 'Entries', child: AuditList(entries: rows, showBusiness: true)),
            ],
          );
        },
      ),
    );
  }
}
