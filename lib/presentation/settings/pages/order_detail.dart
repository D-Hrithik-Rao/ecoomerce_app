import 'package:babli_fashion/common/helper/navigator/app_navigator.dart';
import 'package:babli_fashion/common/helper/product/price_format.dart';
import 'package:babli_fashion/common/widgets/appbar/app_bar.dart';
import 'package:babli_fashion/common/widgets/ui/app_ui.dart';
import 'package:babli_fashion/domain/order/entities/order.dart';
import 'package:babli_fashion/presentation/settings/pages/order_items.dart';
import 'package:flutter/material.dart';

import '../../../core/configs/theme/theme_extensions.dart';

class OrderDetailPage extends StatelessWidget {
  final OrderEntity orderEntity;
  const OrderDetailPage({
    required this.orderEntity,
    super.key
    });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: BasicAppbar(
        title: Text(
          'Order #${orderEntity.code}'
        ),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _title(context, 'Order status'),
            const SizedBox(height: 12,),
            Container(
              padding: const EdgeInsets.all(16),
              decoration: AppDecor.card(context),
              child: _status(),
            ),
            const SizedBox(height: 24,),
            _items(context),
            const SizedBox(height: 24,),
            _totals(context),
            const SizedBox(height: 24,),
            _shipping(context)
          ],
        ),
      )
    );
  }

  Widget _title(BuildContext context, String text) {
    return Text(
      text,
      style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16, color: context.palette.textEmphasis),
    );
  }

  Widget _status() {
    return ListView.separated(
      shrinkWrap: true,
      padding: EdgeInsets.zero,
      physics: const NeverScrollableScrollPhysics(),
      itemBuilder: (context, index) {
        var palette = context.palette;
        var step = orderEntity.orderStatus[index];
        return Row(
          children: [
            Container(
              height: 30,
              width: 30,
              decoration: BoxDecoration(
                color: step.done ?
                palette.primary :
                palette.statusPending,
                shape: BoxShape.circle,
                // Keeps the white pending dot visible on the light
                // scaffold; outlineStrong is transparent in dark.
                border: step.done ? null :
                Border.all(color: palette.outlineStrong, width: 1.5)
              ),
              child: step.done ? Icon(
                Icons.check_rounded,
                size: 18,
                color: palette.onPrimary
              )  : Container(),
            ),
            const SizedBox(width: 14,),
            Expanded(
              child: Text(
                step.title,
                style: TextStyle(
                  fontWeight: FontWeight.w500,
                  fontSize: 15,
                  color: step.done ? palette.textEmphasis : palette.textMuted
                ),
              ),
            ),
            Text(
              step.createdDate.toDate().toString().split(' ')[0],
              style: TextStyle(
                fontWeight: FontWeight.w400,
                fontSize: 13,
                color: step.done ? palette.textEmphasis : palette.textMuted
              ),
            )
          ],
        );
      },
      separatorBuilder: (context, index) => const SizedBox(height: 28,),
      reverse: true,
      itemCount: orderEntity.orderStatus.length
    );
  }

  Widget _items(BuildContext context) {
    var palette = context.palette;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _title(context, 'Order Items'),
        const SizedBox(height: 12, ),
        Material(
          color: Colors.transparent,
          child: Ink(
            decoration: AppDecor.card(context),
            child: InkWell(
              borderRadius: BorderRadius.circular(16),
              onTap: (){
                AppNavigator.push(context, OrderItemsPage(products: orderEntity.products));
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
                        Icons.shopping_bag_outlined,
                        size: 22,
                        color: context.isDarkMode ? palette.textEmphasis : palette.primary,
                      ),
                    ),
                    const SizedBox(width: 14, ),
                    Expanded(
                      child: Text(
                        '${orderEntity.products.length} Items',
                        style: TextStyle(
                          fontWeight: FontWeight.w500,
                          fontSize: 16,
                          color: palette.textEmphasis
                        ),
                      ),
                    ),
                    Text(
                      'View All',
                      style: TextStyle(
                        fontWeight: FontWeight.w500,
                        fontSize: 14,
                        color: context.isDarkMode ? palette.textEmphasis : palette.primary
                      ),
                    )
                  ],
                ),
              ),
            ),
          ),
        )
      ],
    );
  }

  /// Subtotal, the shipping fee and COD charge stored with the order, and
  /// the grand total.
  Widget _totals(BuildContext context) {
    var palette = context.palette;
    Widget row(String label, String value, {bool total = false}) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          children: [
            Expanded(
              child: Text(
                label,
                style: TextStyle(
                  color: total ? palette.textEmphasis : palette.textMuted,
                  fontWeight: total ? FontWeight.w700 : FontWeight.w400,
                  fontSize: total ? 16 : 14,
                ),
              ),
            ),
            Text(
              value,
              style: TextStyle(
                color: palette.textEmphasis,
                fontWeight: total ? FontWeight.w700 : FontWeight.w500,
                fontSize: total ? 16 : 14,
              ),
            ),
          ],
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _title(context, 'Payment summary'),
        const SizedBox(height: 12),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          decoration: AppDecor.card(context),
          child: Column(
            children: [
              row('Subtotal', PriceFormat.rupees(orderEntity.totalPrice)),
              row('Shipping', PriceFormat.rupees(orderEntity.shippingFee)),
              if (orderEntity.codCharge > 0)
                row('Cash on delivery charge', PriceFormat.rupees(orderEntity.codCharge)),
              Divider(height: 16, color: context.isDarkMode ? palette.border : palette.divider),
              row('Total', PriceFormat.rupees(orderEntity.grandTotal), total: true),
            ],
          ),
        ),
      ],
    );
  }

  Widget _shipping(BuildContext context) {
    var palette = context.palette;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _title(context, 'Shipping details'),
        const SizedBox(height: 12, ),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(16),
          decoration: AppDecor.card(context),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.location_on_outlined, color: palette.iconMuted, size: 22),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  orderEntity.shippingAddress.trim().isEmpty ? 'No address given' : orderEntity.shippingAddress,
                  style: TextStyle(fontSize: 14, height: 1.4, color: palette.textPrimary),
                ),
              ),
            ],
          )
        )
      ],
    );
  }
}
