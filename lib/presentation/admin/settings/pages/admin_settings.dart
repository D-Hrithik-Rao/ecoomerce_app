import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../widgets/admin_app_bar.dart';
import '../bloc/admin_settings_cubits.dart';
import '../widgets/amc_tab.dart';
import '../widgets/payments_tab.dart';
import '../widgets/store_settings_tab.dart';

/// Admin Settings: Store (shipping fee and contacts), Payments & Shipping
/// (the providers the platform allows, cash on delivery) and AMC.
class AdminSettingsPage extends StatelessWidget {
  /// "Today" for the AMC dates (tests pass a fixed day).
  final DateTime ? today;
  final OpenPaymentLink ? openPaymentLink;

  const AdminSettingsPage({this.today, this.openPaymentLink, super.key});

  @override
  Widget build(BuildContext context) {
    AmcCubit ? shellAmc;
    try {
      shellAmc = BlocProvider.of<AmcCubit>(context);
    } catch (_) {
      shellAmc = null;
    }
    return MultiBlocProvider(
      providers: [
        BlocProvider(create: (context) => StoreSettingsCubit()..load()),
        BlocProvider(create: (context) => IntegrationsCubit()..load()),
        // The admin shell already loads the AMC for its banner.
        if (shellAmc != null)
          BlocProvider<AmcCubit>.value(value: shellAmc)
        else
          BlocProvider(create: (context) => AmcCubit()..load()),
      ],
      child: DefaultTabController(
        length: 3,
        child: Scaffold(
          appBar: const AdminAppBar(
            title: 'Settings',
            bottom: TabBar(
              isScrollable: true,
              tabAlignment: TabAlignment.start,
              tabs: [
                Tab(text: 'Store'),
                Tab(text: 'Payments & Shipping'),
                Tab(text: 'AMC'),
              ],
            ),
          ),
          body: TabBarView(
            children: [
              const StoreSettingsTab(),
              const PaymentsTab(),
              openPaymentLink == null ? AmcTab(today: today) : AmcTab(today: today, openLink: openPaymentLink!),
            ],
          ),
        ),
      ),
    );
  }
}
