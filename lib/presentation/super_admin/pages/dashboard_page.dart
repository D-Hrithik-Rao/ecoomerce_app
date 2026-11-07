import 'package:babli_fashion/core/configs/theme/theme_extensions.dart';
import 'package:babli_fashion/core/di/locator.dart';
import 'package:babli_fashion/domain/super_admin/entities/business.dart';
import 'package:babli_fashion/domain/super_admin/entities/records.dart';
import 'package:babli_fashion/domain/super_admin/logic/amc_logic.dart';
import 'package:babli_fashion/domain/super_admin/logic/dashboard_summary.dart';
import 'package:babli_fashion/domain/super_admin/repository/super_admin_repository.dart';
import 'package:babli_fashion/presentation/admin/helpers/admin_format.dart';
import 'package:babli_fashion/presentation/admin/widgets/admin_cards.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../super_admin_router.dart';
import '../widgets/audit_list.dart';
import '../widgets/sa_shell.dart';
import '../widgets/sa_ui.dart';

/// KPIs computed on the device from the businesses list (no stats documents
/// on the free plan), AMC lists and recent platform activity.
class DashboardPage extends StatefulWidget {
  const DashboardPage({super.key});

  @override
  State<DashboardPage> createState() => _DashboardPageState();
}

class _DashboardPageState extends State<DashboardPage> {
  final _repo = sl<SuperAdminRepository>();
  late final Stream<List<BusinessRecord>> _businesses = _repo.watchBusinesses();
  late final Stream<List<AuditEntry>> _recent = _repo.watchPlatformAudit(limit: 10);
  late final Stream<PlatformDefaults> _defaults = _repo.watchDefaults();

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<PlatformDefaults>(
      stream: _defaults,
      // Built-in defaults until the document arrives (or when unreadable).
      builder: (context, snap) => _build(context, snap.data ?? const PlatformDefaults()),
    );
  }

  Widget _build(BuildContext context, PlatformDefaults defaults) {
    var palette = context.palette;
    return SaPage(
      title: 'Dashboard',
      actions: [
        IconButton(
          tooltip: 'Create business',
          icon: const Icon(Icons.add_business_outlined),
          onPressed: () => context.go(SuperAdminRoutes.createBusiness),
        ),
      ],
      body: StreamView<List<BusinessRecord>>(
        stream: _businesses,
        loadingMessage: 'Loading businesses…',
        builder: (context, businesses) {
          var today = DateTime.now();
          var summary = DashboardSummary.compute(businesses, today, defaults: defaults);
          var window = summary.windowDays;
          var due = {for (var b in summary.reminderDue) b.id};
          return SaPageBody(
            children: [
              SaWrapGrid(
                minWidth: 170,
                children: [
                  StatCard(
                    label: 'Businesses',
                    value: '${summary.total}',
                    icon: Icons.storefront_outlined,
                    onTap: () => context.go(SuperAdminRoutes.businesses),
                  ),
                  StatCard(label: 'Active', value: '${summary.active}', icon: Icons.check_circle_outline, accent: palette.success),
                  StatCard(label: 'Locked', value: '${summary.locked}', icon: Icons.lock_outline_rounded, accent: palette.danger),
                  StatCard(
                    label: 'AMC expiring ($window days)',
                    value: '${summary.expiring.length}',
                    icon: Icons.event_outlined,
                    accent: palette.warning,
                  ),
                  StatCard(label: 'AMC expired', value: '${summary.expired.length}', icon: Icons.event_busy_outlined, accent: palette.danger),
                  StatCard(label: 'AMC unpaid', value: '${summary.unpaid.length}', icon: Icons.currency_rupee_rounded, accent: palette.info),
                ],
              ),
              const SizedBox(height: 16),
              LayoutBuilder(builder: (context, constraints) {
                var lists = [
                  _AmcList(title: 'AMC expiring soon', businesses: summary.expiring, today: today, reminderDue: due,
                    empty: window == 0 ? 'No AMC ends today.' : 'No AMC ends in the next $window days.'),
                  _AmcList(title: 'AMC expired', businesses: summary.expired, today: today, reminderDue: due,
                    empty: 'No expired AMC.'),
                  _AmcList(title: 'AMC payment due', businesses: summary.unpaid, today: today, reminderDue: due,
                    empty: 'Nothing unpaid.'),
                ];
                if (constraints.maxWidth < 900) {
                  return Column(children: [for (var l in lists) Padding(padding: const EdgeInsets.only(bottom: 12), child: l)]);
                }
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (var i = 0; i < lists.length; i++) ...[
                      if (i > 0) const SizedBox(width: 12),
                      Expanded(child: lists[i]),
                    ],
                  ],
                );
              }),
              const SizedBox(height: 12),
              AdminSection(
                title: 'Recent activity',
                trailing: TextButton(
                  onPressed: () => context.go(SuperAdminRoutes.activity),
                  child: const Text('View all'),
                ),
                child: StreamView<List<AuditEntry>>(
                  stream: _recent,
                  compact: true,
                  builder: (context, entries) => AuditList(entries: entries, showBusiness: true),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _AmcList extends StatelessWidget {
  final String title;
  final List<BusinessRecord> businesses;
  final DateTime today;
  final String empty;

  /// Ids of the businesses whose reminder is due today (from the reminder
  /// days in Platform settings).
  final Set<String> reminderDue;

  const _AmcList({
    required this.title,
    required this.businesses,
    required this.today,
    required this.empty,
    this.reminderDue = const {},
  });

  @override
  Widget build(BuildContext context) {
    var palette = context.palette;
    return AdminSection(
      title: '$title (${businesses.length})',
      child: businesses.isEmpty
        ? Text(empty, style: TextStyle(color: palette.textMuted))
        : Column(
            children: [
              for (var b in businesses.take(8))
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: Text(b.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                  subtitle: Text(reminderDue.contains(b.id) ? '${_subtitle(b)} · Reminder due today' : _subtitle(b)),
                  trailing: PaymentStatusPill(status: b.amc.paymentStatus),
                  onTap: () => context.go(SuperAdminRoutes.business(b.id, tab: 'amc')),
                ),
              if (businesses.length > 8)
                Align(
                  alignment: Alignment.centerLeft,
                  child: Text('and ${businesses.length - 8} more', style: TextStyle(color: palette.textMuted)),
                ),
            ],
          ),
    );
  }

  String _subtitle(BusinessRecord b) {
    var left = AmcLogic.daysLeft(b.amc.endDate, today);
    var end = AdminFormat.date(AmcLogic.parseDate(b.amc.endDate));
    if (left == null) return 'No end date';
    if (left < 0) return 'Ended $end (${-left} days ago)';
    if (left == 0) return 'Ends today';
    return 'Ends $end (in $left days)';
  }
}
