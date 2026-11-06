import 'package:babli_fashion/core/di/locator.dart';
import 'package:babli_fashion/domain/super_admin/entities/business.dart';
import 'package:babli_fashion/domain/super_admin/repository/super_admin_repository.dart';
import 'package:babli_fashion/presentation/admin/widgets/admin_responsive_list.dart';
import 'package:babli_fashion/presentation/admin/widgets/admin_states.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../super_admin_router.dart';
import '../widgets/sa_shell.dart';
import '../widgets/sa_ui.dart';
import 'business_tabs/activity_tab.dart';
import 'business_tabs/admins_keys_tab.dart';
import 'business_tabs/amc_tab.dart';
import 'business_tabs/integrations_tab.dart';
import 'business_tabs/profile_tab.dart';

/// One business: Profile & branding | Admins & keys | AMC |
/// Shipping & payments | Activity.
class BusinessDetailPage extends StatefulWidget {
  static const tabs = ['profile', 'keys', 'amc', 'shipping', 'activity'];

  final String businessId;
  final String ? initialTab;

  const BusinessDetailPage({required this.businessId, this.initialTab, super.key});

  @override
  State<BusinessDetailPage> createState() => _BusinessDetailPageState();
}

class _BusinessDetailPageState extends State<BusinessDetailPage> {
  late final Stream<BusinessRecord?> _business = sl<SuperAdminRepository>().watchBusiness(widget.businessId);

  @override
  Widget build(BuildContext context) {
    var initial = BusinessDetailPage.tabs.indexOf(widget.initialTab ?? '');
    return DefaultTabController(
      length: BusinessDetailPage.tabs.length,
      initialIndex: initial < 0 ? 0 : initial,
      child: StreamView<BusinessRecord?>(
        stream: _business,
        builder: (context, business) {
          if (business == null) {
            return SaPage(
              title: widget.businessId,
              body: AdminEmptyView(
                icon: Icons.search_off_rounded,
                title: 'Business not found',
                message: 'There is no business with the id "${widget.businessId}".',
                action: OutlinedButton(
                  onPressed: () => context.go(SuperAdminRoutes.businesses),
                  child: const Text('Back to businesses'),
                ),
              ),
            );
          }
          return SaPage(
            title: business.name,
            actions: [
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: Center(child: BusinessStatusPill(status: business.status, lockMode: business.lockMode)),
              ),
            ],
            bottom: const TabBar(
              isScrollable: true,
              tabAlignment: TabAlignment.start,
              tabs: [
                Tab(text: 'Profile & branding'),
                Tab(text: 'Admins & keys'),
                Tab(text: 'AMC'),
                Tab(text: 'Shipping & payments'),
                Tab(text: 'Activity'),
              ],
            ),
            body: TabBarView(
              children: [
                KeepAlivePage(child: ProfileTab(business: business)),
                KeepAlivePage(child: AdminsKeysTab(business: business)),
                KeepAlivePage(child: AmcTab(business: business)),
                KeepAlivePage(child: IntegrationsTab(business: business)),
                KeepAlivePage(child: ActivityTab(businessId: business.id)),
              ],
            ),
          );
        },
      ),
    );
  }
}
