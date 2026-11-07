import 'package:babli_fashion/common/bloc/button/button_state_cubit.dart';
import 'package:babli_fashion/common/helper/cart/cart.dart';
import 'package:babli_fashion/common/helper/product/price_format.dart';
import 'package:babli_fashion/common/widgets/button/basic_reactive_button.dart';
import 'package:babli_fashion/common/widgets/ui/app_ui.dart';
import 'package:babli_fashion/core/configs/theme/theme_extensions.dart';
import 'package:babli_fashion/data/order/models/order_registration_req.dart';
import 'package:babli_fashion/domain/order/entities/checkout_quote.dart';
import 'package:babli_fashion/domain/order/usecases/order_registration.dart';
import 'package:babli_fashion/presentation/cart/bloc/checkout_quote_cubit.dart';
import 'package:babli_fashion/presentation/cart/pages/order_placed.dart';
import 'package:babli_fashion/presentation/session/session_resolver.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../../../common/bloc/button/button_state.dart';
import '../../../common/helper/navigator/app_navigator.dart';
import '../../../common/widgets/appbar/app_bar.dart';
import '../../../domain/order/entities/product_ordered.dart';

/// Shipping address, payment method (cash on delivery) and the order
/// summary. The fees come from the store's settings ([CheckoutQuote]) and
/// the order is placed with exactly those fees, so the total shown is the
/// total stored.
class CheckOutPage extends StatelessWidget {
  final List<ProductOrderedEntity> products;
   CheckOutPage({
     required this.products,
     super.key
   });

  final TextEditingController _addressCon = TextEditingController();

  double get _subtotal => CartHelper.calculateCartSubtotal(products);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: const BasicAppbar(
        title: Text(
          'Checkout'
        ),
      ),
      body: MultiBlocProvider(
        providers: [
          BlocProvider(create: (context) => ButtonStateCubit()),
          BlocProvider(create: (context) => CheckoutQuoteCubit()..load(_subtotal)),
        ],
        child: BlocListener < ButtonStateCubit, ButtonState > (
          listener: (context, state) {
            if (state is ButtonSuccessState) {
              AppNavigator.pushAndRemove(context,const OrderPlacedPage());
            }
            if (state is ButtonFailureState) {
              var snackbar = SnackBar(content: Text(state.errorMessage), behavior: SnackBarBehavior.floating, );
              ScaffoldMessenger.of(context).showSnackBar(snackbar);
              // Locked since the session started: show the store's page.
              if (state.errorMessage == CheckoutQuote.storeClosed) {
                const SessionResolver().refreshAccess(context);
              }
            }
          },
          child: BlocBuilder<CheckoutQuoteCubit, CheckoutQuote ?>(
            builder: (context, quote) {
              return Column(
                children: [
                  Expanded(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _sectionTitle(context, 'Shipping address'),
                          const SizedBox(height: 10),
                          _addressField(context),
                          const SizedBox(height: 24),
                          _sectionTitle(context, 'Payment method'),
                          const SizedBox(height: 10),
                          _paymentMethod(context, quote),
                          const SizedBox(height: 24),
                          _sectionTitle(context, 'Order summary'),
                          const SizedBox(height: 10),
                          _summary(context, quote),
                        ],
                      ),
                    ),
                  ),
                  SafeArea(
                    top: false,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (quote?.blockedReason != null) ...[
                            _blockedMessage(context, quote!.blockedReason!),
                            const SizedBox(height: 10),
                          ],
                          if (quote != null && !quote.feesKnown) ...[
                            TextButton.icon(
                              key: const ValueKey('checkout-retry-fees'),
                              onPressed: () => context.read<CheckoutQuoteCubit>().load(_subtotal),
                              icon: const Icon(Icons.refresh_rounded),
                              label: const Text('Retry'),
                            ),
                            const SizedBox(height: 4),
                          ],
                          _placeOrderButton(context, quote),
                        ],
                      ),
                    ),
                  )
                ],
              );
            }
          ),
        ),
      ),
    );
  }

  Widget _placeOrderButton(BuildContext context, CheckoutQuote ? quote) {
    var palette = context.palette;
    var label = Text(
      'Place Order',
      style: TextStyle(color: palette.onPrimary, fontWeight: FontWeight.w500, fontSize: 16),
    );
    if (quote == null || !quote.canPlaceOrder) {
      return ElevatedButton(
        key: const ValueKey('place-order-disabled'),
        onPressed: null,
        style: ElevatedButton.styleFrom(minimumSize: const Size.fromHeight(52)),
        child: quote == null
          ? SizedBox(height: 22, width: 22, child: CircularProgressIndicator(strokeWidth: 2.5, color: palette.textMuted))
          : Text('Place Order', style: TextStyle(color: palette.textMuted, fontWeight: FontWeight.w500, fontSize: 16)),
      );
    }
    return BasicReactiveButton(
      content: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          label,
          Text(
            PriceFormat.rupees(quote.total),
            style: TextStyle(color: palette.onPrimary, fontWeight: FontWeight.w700, fontSize: 16),
          ),
        ],
      ),
      onPressed: () {
        context.read < ButtonStateCubit > ().execute(
          usecase: OrderRegistrationUseCase(),
          params: OrderRegistrationReq(
            products: products,
            createdDate: DateTime.now().toString(),
            itemCount: products.length,
            totalPrice: _subtotal,
            shippingAddress: _addressCon.text,
            fees: quote.fees,
          )
        );
      }
    );
  }

  Widget _blockedMessage(BuildContext context, String message) {
    var palette = context.palette;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: palette.warning.withValues(alpha: context.isDarkMode ? 0.18 : 0.10),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: palette.warning.withValues(alpha: 0.5)),
      ),
      child: Row(
        children: [
          Icon(Icons.info_outline_rounded, size: 20, color: palette.warning),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message,
              key: const ValueKey('checkout-blocked-reason'),
              style: TextStyle(color: palette.textPrimary, fontSize: 14),
            ),
          ),
        ],
      ),
    );
  }

  Widget _sectionTitle(BuildContext context, String text) {
    return Text(
      text,
      style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16, color: context.palette.textEmphasis),
    );
  }

  Widget _addressField(BuildContext context) {
    return TextField(
      controller: _addressCon,
      minLines: 3,
      maxLines: 5,
      decoration: InputDecoration(
        hintText: 'House number, street, city and PIN code',
        prefixIcon: Padding(
          padding: const EdgeInsets.only(bottom: 40),
          child: Icon(Icons.location_on_outlined, color: context.palette.iconMuted),
        ),
      ),
    );
  }

  Widget _paymentMethod(BuildContext context, CheckoutQuote ? quote) {
    var palette = context.palette;
    var available = quote != null && quote.codEnabled;
    var accent = context.isDarkMode ? palette.textEmphasis : palette.primary;
    var charge = quote?.fees.codCharge ?? 0;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: AppDecor.card(context),
      child: Row(
        children: [
          Container(
            height: 40,
            width: 40,
            decoration: BoxDecoration(color: palette.primarySoft, shape: BoxShape.circle),
            child: Icon(Icons.payments_outlined, size: 22, color: accent),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Cash on Delivery',
                  style: TextStyle(fontWeight: FontWeight.w500, fontSize: 15, color: palette.textEmphasis),
                ),
                const SizedBox(height: 2),
                Text(
                  quote == null
                    ? 'Checking payment options…'
                    : !available
                      ? 'Not available right now'
                      : charge > 0
                        ? 'Pay when your order arrives · ${PriceFormat.rupees(charge)} COD charge'
                        : 'Pay when your order arrives',
                  style: TextStyle(fontSize: 12, color: palette.textMuted),
                ),
              ],
            ),
          ),
          Icon(
            available ? Icons.radio_button_checked_rounded : Icons.radio_button_off_rounded,
            color: available ? accent : palette.iconMuted,
          ),
        ],
      ),
    );
  }

  Widget _summary(BuildContext context, CheckoutQuote ? quote) {
    var palette = context.palette;
    Widget row(String label, String value, {bool total = false, Key ? key}) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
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
              key: key,
              style: TextStyle(
                color: total && !context.isDarkMode ? palette.primary : palette.textEmphasis,
                fontWeight: total ? FontWeight.w700 : FontWeight.w500,
                fontSize: total ? 18 : 14,
              ),
            ),
          ],
        ),
      );
    }

    var note = quote?.freeShippingNote;
    var shipping = quote?.fees.shippingFee;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      decoration: AppDecor.card(context),
      child: Column(
        children: [
          row('Items', '${products.length}'),
          row('Subtotal', PriceFormat.rupees(_subtotal)),
          row('Shipping', shipping == null ? '…' : (shipping == 0 ? 'Free' : PriceFormat.rupees(shipping)),
            key: const ValueKey('checkout-shipping')),
          if ((quote?.fees.codCharge ?? 0) > 0)
            row('COD charge', PriceFormat.rupees(quote!.fees.codCharge), key: const ValueKey('checkout-cod-charge')),
          if (note != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Row(
                children: [
                  Icon(Icons.local_shipping_outlined, size: 16, color: palette.success),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(note, style: TextStyle(color: palette.textMuted, fontSize: 12)),
                  ),
                ],
              ),
            ),
          Divider(height: 16, color: context.isDarkMode ? palette.border : palette.divider),
          row('Total', quote == null ? '…' : PriceFormat.rupees(quote.total), total: true,
            key: const ValueKey('checkout-total')),
        ],
      ),
    );
  }
}
