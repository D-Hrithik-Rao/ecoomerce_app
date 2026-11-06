import 'package:babli_fashion/common/helper/navigator/app_navigator.dart';
import 'package:babli_fashion/common/widgets/appbar/app_bar.dart';
import 'package:babli_fashion/common/widgets/ui/app_ui.dart';
import 'package:babli_fashion/presentation/settings/bloc/orders_display_cubit.dart';
import 'package:babli_fashion/presentation/settings/pages/order_detail.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/configs/theme/theme_extensions.dart';
import '../../../domain/order/entities/order.dart';
import '../bloc/orders_display_state.dart';

class MyOrdersPage extends StatelessWidget {
  const MyOrdersPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: const BasicAppbar(
          title: Text(
            'My Orders'
          ),
        ),
        body: BlocProvider(
          create: (context) => OrdersDisplayCubit()..displayOrders(),
          child: BlocBuilder<OrdersDisplayCubit,OrdersDisplayState>(
            builder: (context, state) {
              if (state is OrdersLoading) {
                return const Center(
                  child: CircularProgressIndicator(),
                );
              }
              if (state is OrdersLoaded){
                if (state.orders.isEmpty) {
                  return const EmptyState(
                    icon: Icons.receipt_long_outlined,
                    title: 'No orders yet',
                    message: 'Orders you place will show up here.',
                  );
                }
                return _orders(state.orders);
              }

              if (state is LoadOrdersFailure){
                return EmptyState(
                  icon: Icons.error_outline_rounded,
                  title: "Couldn't load your orders",
                  message: state.errorMessage,
                );
              }
              return Container();
            },
          )
        )
    );
  }

  Widget _orders(List<OrderEntity> orders) {
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
        itemBuilder: (context, index) {
          var palette = context.palette;
          var order = orders[index];
          return Material(
            color: Colors.transparent,
            child: Ink(
              decoration: AppDecor.card(context),
              child: InkWell(
                borderRadius: BorderRadius.circular(16),
                onTap: (){
                  AppNavigator.push(
                    context,
                    OrderDetailPage(orderEntity: order,)
                  );
                },
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Row(
                    children: [
                      Container(
                        height: 44,
                        width: 44,
                        decoration: BoxDecoration(color: palette.primarySoft, shape: BoxShape.circle),
                        child: Icon(
                          Icons.receipt_long_outlined,
                          size: 22,
                          color: context.isDarkMode ? palette.textEmphasis : palette.primary,
                        ),
                      ),
                      const SizedBox(width: 14, ),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Order #${order.code}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontWeight: FontWeight.w500,
                                fontSize: 16,
                                color: palette.textEmphasis
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '${order.products.length} ${order.products.length == 1 ? 'item' : 'items'}',
                              style: TextStyle(
                                fontWeight: FontWeight.w400,
                                fontSize: 12,
                                color: palette.textMuted
                              ),
                            ),
                          ],
                        ),
                      ),
                      Icon(Icons.chevron_right_rounded, color: palette.iconMuted),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
        separatorBuilder: (context, index) => const SizedBox(height: 12, ),
        itemCount: orders.length
    );
  }
}
