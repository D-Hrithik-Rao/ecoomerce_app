import 'package:babli_fashion/common/helper/cart/cart.dart';
import 'package:babli_fashion/common/helper/navigator/app_navigator.dart';
import 'package:babli_fashion/common/helper/product/price_format.dart';
import 'package:babli_fashion/common/widgets/button/basic_app_button.dart';
import 'package:babli_fashion/core/configs/theme/theme_extensions.dart';
import 'package:babli_fashion/domain/order/entities/checkout_quote.dart';
import 'package:babli_fashion/presentation/cart/bloc/checkout_quote_cubit.dart';
import 'package:babli_fashion/presentation/cart/pages/checkout.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../domain/order/entities/product_ordered.dart';

/// Order summary at the bottom of the cart, with the Checkout button. The
/// shipping fee and COD charge are the store's (the same quote checkout
/// uses).
class Checkout extends StatelessWidget {
  final List<ProductOrderedEntity> products;
  const Checkout({
    required this.products,
    super.key
  });

  @override
  Widget build(BuildContext context) {
    var subtotal = CartHelper.calculateCartSubtotal(products);
    return BlocProvider(
      // A new quote whenever the cart's subtotal changes.
      key: ValueKey(subtotal),
      create: (context) => CheckoutQuoteCubit()..load(subtotal),
      child: BlocBuilder<CheckoutQuoteCubit, CheckoutQuote ?>(
        builder: (context, quote) => _summary(context, subtotal, quote),
      ),
    );
  }

  Widget _summary(BuildContext context, double subtotal, CheckoutQuote ? quote) {
    var palette = context.palette;
    var shipping = quote?.fees.shippingFee;
    var codCharge = quote?.fees.codCharge ?? 0;
    var note = quote?.freeShippingNote;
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
              _row(context, 'Subtotal', PriceFormat.rupees(subtotal)),
              const SizedBox(height: 10),
              _row(context, 'Shipping', shipping == null ? '…' : (shipping == 0 ? 'Free' : PriceFormat.rupees(shipping)),
                key: const ValueKey('cart-shipping')),
              if (codCharge > 0) ...[
                const SizedBox(height: 10),
                _row(context, 'COD charge', PriceFormat.rupees(codCharge)),
              ],
              const SizedBox(height: 10),
              _row(context, 'Tax', PriceFormat.rupees(0)),
              if (note != null) ...[
                const SizedBox(height: 8),
                Row(
                  children: [
                    Icon(Icons.local_shipping_outlined, size: 16, color: palette.success),
                    const SizedBox(width: 6),
                    Expanded(child: Text(note, style: TextStyle(color: palette.textMuted, fontSize: 12))),
                  ],
                ),
              ],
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
                    quote == null ? '…' : PriceFormat.rupees(quote.total),
                    key: const ValueKey('cart-total'),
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

  Widget _row(BuildContext context, String label, String value, {Key ? key}) {
    var palette = context.palette;
    return Row(
      children: [
        Expanded(
          child: Text(label, style: TextStyle(color: palette.textMuted, fontSize: 14)),
        ),
        Text(
          value,
          key: key,
          style: TextStyle(fontWeight: FontWeight.w500, fontSize: 14, color: palette.textEmphasis),
        ),
      ],
    );
  }
}
