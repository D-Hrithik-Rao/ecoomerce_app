import 'package:babli_fashion/common/helper/cart/cart.dart';
import 'package:babli_fashion/common/helper/navigator/app_navigator.dart';
import 'package:babli_fashion/common/helper/product/price_format.dart';
import 'package:babli_fashion/common/widgets/button/basic_app_button.dart';
import 'package:babli_fashion/core/configs/theme/theme_extensions.dart';
import 'package:babli_fashion/presentation/cart/pages/checkout.dart';
import 'package:flutter/material.dart';

import '../../../domain/order/entities/product_ordered.dart';

/// Order summary at the bottom of the cart, with the Checkout button.
class Checkout extends StatelessWidget {
  final List<ProductOrderedEntity> products;
  const Checkout({
    required this.products,
    super.key
  });

  @override
  Widget build(BuildContext context) {
    var palette = context.palette;
    return Container(
      decoration: BoxDecoration(
        color: palette.card,
        borderRadius: const BorderRadius.only(topLeft: Radius.circular(24), topRight: Radius.circular(24)),
        boxShadow: [BoxShadow(color: palette.shadow, blurRadius: 16, offset: const Offset(0, -2))],
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _row(context, 'Subtotal', PriceFormat.rupees(CartHelper.calculateCartSubtotal(products))),
              const SizedBox(height: 10),
              _row(context, 'Shipping', PriceFormat.rupees(CartHelper.shippingCost)),
              const SizedBox(height: 10),
              _row(context, 'Tax', PriceFormat.rupees(0)),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 14),
                child: Divider(height: 1, color: context.isDarkMode ? palette.border : palette.divider),
              ),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Total',
                      style: TextStyle(fontWeight: FontWeight.w700, fontSize: 18, color: palette.textEmphasis),
                    ),
                  ),
                  Text(
                    PriceFormat.rupees(CartHelper.calculateCartTotal(products)),
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 20,
                      color: context.isDarkMode ? palette.textEmphasis : palette.primary
                    ),
                  )
                ],
              ),
              const SizedBox(height: 16),
              BasicAppButton(
                onPressed: (){
                  AppNavigator.push(context, CheckOutPage(products: products,));
                },
                title: 'Checkout',
              )
            ],
          ),
        ),
      ),
    );
  }

  Widget _row(BuildContext context, String label, String value) {
    var palette = context.palette;
    return Row(
      children: [
        Expanded(
          child: Text(label, style: TextStyle(color: palette.textMuted, fontSize: 14)),
        ),
        Text(
          value,
          style: TextStyle(fontWeight: FontWeight.w500, fontSize: 14, color: palette.textEmphasis),
        ),
      ],
    );
  }
}
