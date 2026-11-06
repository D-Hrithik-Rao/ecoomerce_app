import 'package:babli_fashion/core/configs/theme/theme_extensions.dart';
import 'package:babli_fashion/presentation/admin/bloc/admin_nav_cubit.dart';
import 'package:babli_fashion/presentation/admin/categories/pages/admin_categories.dart';
import 'package:babli_fashion/presentation/admin/dashboard/pages/admin_dashboard.dart';
import 'package:babli_fashion/presentation/admin/orders/pages/admin_orders.dart';
import 'package:babli_fashion/presentation/admin/products/pages/admin_products.dart';
import 'package:babli_fashion/presentation/admin/users/pages/admin_users.dart';
import 'package:babli_fashion/presentation/admin/widgets/admin_guard.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

/// Entry point of the admin dashboard. Reached after sign-in/splash when the
/// user's ID token carries the `admin` claim, or from Settings for admins.
class AdminShell extends StatelessWidget {
  const AdminShell({super.key});

  @override
  Widget build(BuildContext context) {
    return AdminGuard(
      child: BlocProvider(
        create: (context) => AdminNavCubit(),
        child: const _AdminShellView(),
      ),
    );
  }
}

class _Destination {
  final AdminTab tab;
  final String label;
  final IconData icon;
  final IconData selectedIcon;

  const _Destination(this.tab, this.label, this.icon, this.selectedIcon);
}

const _destinations = [
  _Destination(AdminTab.overview, 'Overview', Icons.space_dashboard_outlined, Icons.space_dashboard),
  _Destination(AdminTab.orders, 'Orders', Icons.receipt_long_outlined, Icons.receipt_long),
  _Destination(AdminTab.products, 'Products', Icons.inventory_2_outlined, Icons.inventory_2),
  _Destination(AdminTab.users, 'Users', Icons.people_outline, Icons.people),
  _Destination(AdminTab.categories, 'Categories', Icons.category_outlined, Icons.category),
];

class _AdminShellView extends StatefulWidget {
  const _AdminShellView();

  @override
  State<_AdminShellView> createState() => _AdminShellViewState();
}

class _AdminShellViewState extends State<_AdminShellView> {
  /// Sections are built on first visit, then kept alive.
  final Set<AdminTab> _visited = {AdminTab.overview};

  Widget _pageFor(AdminTab tab) {
    switch (tab) {
      case AdminTab.overview:
        return const AdminDashboardPage();
      case AdminTab.orders:
        return const AdminOrdersPage();
      case AdminTab.products:
        return const AdminProductsPage();
      case AdminTab.users:
        return const AdminUsersPage();
      case AdminTab.categories:
        return const AdminCategoriesPage();
    }
  }

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<AdminNavCubit, AdminNavState>(
      builder: (context, nav) {
        _visited.add(nav.tab);
        var body = IndexedStack(
          index: nav.tab.index,
          children: [
            for (var tab in AdminTab.values)
              _visited.contains(tab) ? _pageFor(tab) : const SizedBox.shrink(),
          ],
        );

        return PopScope(
          // Back from another section returns to the overview first.
          canPop: nav.tab == AdminTab.overview,
          onPopInvokedWithResult: (didPop, result) {
            if (!didPop) context.read<AdminNavCubit>().select(AdminTab.overview);
          },
          child: LayoutBuilder(
            builder: (context, constraints) {
              if (constraints.maxWidth >= 840) {
                return Scaffold(
                  body: Row(
                    children: [
                      NavigationRail(
                        extended: constraints.maxWidth >= 1200,
                        labelType: constraints.maxWidth >= 1200
                          ? NavigationRailLabelType.none
                          : NavigationRailLabelType.all,
                        selectedIndex: nav.tab.index,
                        onDestinationSelected: (index) =>
                          context.read<AdminNavCubit>().select(AdminTab.values[index]),
                        destinations: [
                          for (var destination in _destinations)
                            NavigationRailDestination(
                              icon: Icon(destination.icon),
                              selectedIcon: Icon(destination.selectedIcon),
                              label: Text(destination.label),
                            ),
                        ],
                      ),
                      const VerticalDivider(width: 1),
                      Expanded(child: body),
                    ],
                  ),
                );
              }
              return Scaffold(
                body: body,
                bottomNavigationBar: DecoratedBox(
                  decoration: BoxDecoration(
                    border: Border(top: BorderSide(color: context.palette.border)),
                  ),
                  child: NavigationBar(
                  selectedIndex: nav.tab.index,
                  onDestinationSelected: (index) =>
                    context.read<AdminNavCubit>().select(AdminTab.values[index]),
                  destinations: [
                    for (var destination in _destinations)
                      NavigationDestination(
                        icon: Icon(destination.icon),
                        selectedIcon: Icon(destination.selectedIcon),
                        label: destination.label,
                      ),
                  ],
                  ),
                ),
              );
            },
          ),
        );
      },
    );
  }
}
