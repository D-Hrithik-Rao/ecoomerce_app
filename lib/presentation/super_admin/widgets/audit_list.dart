import 'package:babli_fashion/core/configs/theme/theme_extensions.dart';
import 'package:babli_fashion/domain/super_admin/entities/records.dart';
import 'package:babli_fashion/presentation/admin/helpers/admin_format.dart';
import 'package:babli_fashion/presentation/admin/widgets/admin_data_table.dart';
import 'package:flutter/material.dart';

/// Audit entries: a table on wide screens, compact rows on phones.
class AuditList extends StatelessWidget {
  final List<AuditEntry> entries;
  final bool showBusiness;

  const AuditList({required this.entries, this.showBusiness = false, super.key});

  @override
  Widget build(BuildContext context) {
    var palette = context.palette;
    if (entries.isEmpty) {
      return Text('No activity yet.', style: TextStyle(color: palette.textMuted));
    }
    return AdminResponsiveTable<AuditEntry>(
      rows: entries,
      columns: [
        AdminDataColumn(label: 'When', cell: (context, e) => Text(AdminFormat.dateTime(e.createdAt))),
        AdminDataColumn(label: 'Action', cell: (context, e) => Text(e.action, style: const TextStyle(fontWeight: FontWeight.w700))),
        if (showBusiness)
          AdminDataColumn(label: 'Business', cell: (context, e) => Text(e.businessId.isEmpty ? '—' : e.businessId)),
        AdminDataColumn(label: 'By', cell: (context, e) => Text(_actor(e))),
        AdminDataColumn(
          label: 'Details',
          cell: (context, e) => ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Text(e.detailsSummary, maxLines: 2, overflow: TextOverflow.ellipsis),
          ),
        ),
      ],
      cardBuilder: (context, e) => Container(
        padding: const EdgeInsets.symmetric(vertical: 4),
        decoration: BoxDecoration(border: Border(bottom: BorderSide(color: palette.divider))),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(child: Text(e.action, style: TextStyle(color: palette.textPrimary, fontWeight: FontWeight.w700))),
                Text(AdminFormat.dateTime(e.createdAt), style: TextStyle(color: palette.textMuted, fontSize: 12)),
              ],
            ),
            const SizedBox(height: 2),
            Text(
              [
                if (showBusiness && e.businessId.isNotEmpty) e.businessId,
                _actor(e),
                if (e.detailsSummary.isNotEmpty) e.detailsSummary,
              ].join(' · '),
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: palette.textMuted, fontSize: 13),
            ),
          ],
        ),
      ),
    );
  }

  static String _actor(AuditEntry e) {
    var role = e.actorRole == 'superAdmin' ? 'Super Admin' : (e.actorRole == 'admin' ? 'Admin' : e.actorRole);
    var uid = e.actorUid.length > 8 ? '${e.actorUid.substring(0, 8)}…' : e.actorUid;
    return uid.isEmpty ? role : '$role $uid';
  }
}
