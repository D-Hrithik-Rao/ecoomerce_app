import 'package:babli_fashion/core/di/locator.dart';
import 'package:babli_fashion/domain/super_admin/entities/records.dart';
import 'package:babli_fashion/domain/super_admin/repository/super_admin_repository.dart';
import 'package:babli_fashion/presentation/admin/widgets/admin_cards.dart';
import 'package:flutter/material.dart';

import '../../widgets/audit_list.dart';
import '../../widgets/sa_ui.dart';

/// The business's AuditLog: Super Admin and admin actions.
class ActivityTab extends StatefulWidget {
  final String businessId;
  const ActivityTab({required this.businessId, super.key});

  @override
  State<ActivityTab> createState() => _ActivityTabState();
}

class _ActivityTabState extends State<ActivityTab> {
  late final Stream<List<AuditEntry>> _entries = sl<SuperAdminRepository>().watchBusinessAudit(widget.businessId);

  @override
  Widget build(BuildContext context) {
    return SaPageBody(
      children: [
        AdminSection(
          title: 'Activity (latest 200)',
          child: StreamView<List<AuditEntry>>(
            stream: _entries,
            compact: true,
            builder: (context, entries) => AuditList(entries: entries),
          ),
        ),
      ],
    );
  }
}
