import 'dart:async';

import 'package:babli_fashion/core/configs/theme/theme_extensions.dart';
import 'package:babli_fashion/core/di/locator.dart';
import 'package:babli_fashion/domain/super_admin/entities/business.dart';
import 'package:babli_fashion/domain/super_admin/entities/records.dart';
import 'package:babli_fashion/domain/super_admin/logic/amc_logic.dart';
import 'package:babli_fashion/domain/super_admin/logic/dashboard_summary.dart';
import 'package:babli_fashion/domain/super_admin/repository/super_admin_repository.dart';
import 'package:babli_fashion/presentation/admin/helpers/admin_format.dart';
import 'package:babli_fashion/presentation/admin/widgets/admin_data_table.dart';
import 'package:babli_fashion/presentation/admin/widgets/admin_states.dart';
import 'package:babli_fashion/presentation/admin/widgets/filter_controls.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../super_admin_router.dart';
import '../widgets/branding_preview.dart';
import '../widgets/sa_shell.dart';
import '../widgets/sa_ui.dart';

enum _StatusFilter { all, active, locked }

class BusinessesPage extends StatefulWidget {
  const BusinessesPage({super.key});

  @override
  State<BusinessesPage> createState() => _BusinessesPageState();
}

class _BusinessesPageState extends State<BusinessesPage> {
  late final Stream<List<BusinessRecord>> _businesses = sl<SuperAdminRepository>().watchBusinesses();
  final _search = TextEditingController();
  _StatusFilter _status = _StatusFilter.all;
  AmcFilter _amc = AmcFilter.all;
  StreamSubscription<PlatformDefaults> ? _defaultsSub;

  /// "Expiring" window: the largest reminder day of Platform settings.
  int _window = AmcLogic.reminderWindowDays(const PlatformDefaults().reminderDaysBefore);

  @override
  void initState() {
    super.initState();
    _defaultsSub = sl<SuperAdminRepository>().watchDefaults().listen(
      (d) {
        var window = AmcLogic.reminderWindowDays(d.reminderDaysBefore);
        if (mounted && window != _window) setState(() => _window = window);
      },
      onError: (Object _) {},
    );
  }

  @override
  void dispose() {
    _defaultsSub?.cancel();
    _search.dispose();
    super.dispose();
  }

  bool get _filtered => _status != _StatusFilter.all || _amc != AmcFilter.all || _search.text.isNotEmpty;

  @override
  Widget build(BuildContext context) {
    return SaPage(
      title: 'Businesses',
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => context.go(SuperAdminRoutes.createBusiness),
        icon: const Icon(Icons.add_business_outlined),
        label: const Text('Create business'),
      ),
      body: StreamView<List<BusinessRecord>>(
        stream: _businesses,
        loadingMessage: 'Loading businesses…',
        builder: (context, all) {
          var today = DateTime.now();
          var window = _window;
          var rows = all.where((b) {
            if (_status == _StatusFilter.active && b.isLocked) return false;
            if (_status == _StatusFilter.locked && !b.isLocked) return false;
            return DashboardSummary.matchesAmcFilter(b, _amc, today, windowDays: window) && DashboardSummary.matchesSearch(b, _search.text);
          }).toList();
          return SaPageBody(
            children: [
              AdminSearchField(
                controller: _search,
                hint: 'Search by name, id, GSTIN, contact or city',
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  FilterMenuChip<_StatusFilter>(
                    label: 'Status',
                    value: _status,
                    defaultValue: _StatusFilter.all,
                    options: const [
                      FilterOption(_StatusFilter.all, 'All'),
                      FilterOption(_StatusFilter.active, 'Active'),
                      FilterOption(_StatusFilter.locked, 'Locked'),
                    ],
                    onSelected: (v) => setState(() => _status = v),
                  ),
                  FilterMenuChip<AmcFilter>(
                    label: 'AMC',
                    value: _amc,
                    defaultValue: AmcFilter.all,
                    options: [
                      const FilterOption(AmcFilter.all, 'All'),
                      const FilterOption(AmcFilter.ok, 'OK'),
                      FilterOption(AmcFilter.expiring, 'Expiring ($window days)'),
                      const FilterOption(AmcFilter.expired, 'Expired'),
                      const FilterOption(AmcFilter.none, 'No AMC'),
                      const FilterOption(AmcFilter.unpaid, 'Payment due'),
                    ],
                    onSelected: (v) => setState(() => _amc = v),
                  ),
                ],
              ),
              ResultCountRow(
                text: '${rows.length} of ${AdminFormat.plural(all.length, 'business', 'businesses')}',
                onClear: _filtered
                  ? () => setState(() {
                      _search.clear();
                      _status = _StatusFilter.all;
                      _amc = AmcFilter.all;
                    })
                  : null,
              ),
              if (all.isEmpty)
                const SizedBox(
                  height: 320,
                  child: AdminEmptyView(
                    icon: Icons.storefront_outlined,
                    title: 'No businesses yet',
                    message: 'Create the first business to get started.',
                  ),
                )
              else if (rows.isEmpty)
                const SizedBox(
                  height: 240,
                  child: AdminEmptyView(icon: Icons.search_off_rounded, title: 'No business matches the filters'),
                )
              else
                AdminResponsiveTable<BusinessRecord>(
                  rows: rows,
                  onRowTap: (b) => context.go(SuperAdminRoutes.business(b.id)),
                  columns: [
                    AdminDataColumn(
                      label: 'Business',
                      cell: (context, b) => Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          BusinessLogo(url: b.profile.logoUrl, color: b.profile.primaryColor, size: 28),
                          const SizedBox(width: 10),
                          Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(b.name, style: const TextStyle(fontWeight: FontWeight.w700)),
                              Text(b.id, style: TextStyle(color: context.palette.textMuted, fontSize: 12)),
                            ],
                          ),
                        ],
                      ),
                    ),
                    AdminDataColumn(label: 'Status', cell: (context, b) => BusinessStatusPill(status: b.status, lockMode: b.lockMode)),
                    AdminDataColumn(label: 'AMC', cell: (context, b) => AmcStatePill(state: DashboardSummary.amcStateOf(b, today, windowDays: window))),
                    AdminDataColumn(label: 'AMC ends', cell: (context, b) => Text(AdminFormat.date(AmcLogic.parseDate(b.amc.endDate)))),
                    AdminDataColumn(label: 'Payment', cell: (context, b) => PaymentStatusPill(status: b.amc.paymentStatus)),
                    AdminDataColumn(label: 'Tenant', cell: (context, b) => Text(b.profile.tenantId.isEmpty ? '(project pool)' : b.profile.tenantId)),
                    AdminDataColumn(label: 'Contact', cell: (context, b) => Text(b.profile.contact.email.isEmpty ? b.profile.contact.phone : b.profile.contact.email)),
                  ],
                  cardBuilder: (context, b) => _BusinessCard(business: b, today: today, windowDays: window),
                ),
              const SizedBox(height: 72),
            ],
          );
        },
      ),
    );
  }
}

class _BusinessCard extends StatelessWidget {
  final BusinessRecord business;
  final DateTime today;
  final int windowDays;

  const _BusinessCard({required this.business, required this.today, required this.windowDays});

  @override
  Widget build(BuildContext context) {
    var palette = context.palette;
    var b = business;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => context.go(SuperAdminRoutes.business(b.id)),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              BusinessLogo(url: b.profile.logoUrl, color: b.profile.primaryColor, size: 44),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(b.name, style: TextStyle(color: palette.textPrimary, fontWeight: FontWeight.w700, fontSize: 16)),
                    Text(
                      '${b.id} · AMC ends ${AdminFormat.date(AmcLogic.parseDate(b.amc.endDate))}',
                      style: TextStyle(color: palette.textMuted, fontSize: 13),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        BusinessStatusPill(status: b.status, lockMode: b.lockMode),
                        AmcStatePill(state: DashboardSummary.amcStateOf(b, today, windowDays: windowDays)),
                        if (b.amc.paymentStatus.isNotEmpty) PaymentStatusPill(status: b.amc.paymentStatus),
                      ],
                    ),
                  ],
                ),
              ),
              Icon(Icons.chevron_right_rounded, color: palette.iconMuted),
            ],
          ),
        ),
      ),
    );
  }
}
