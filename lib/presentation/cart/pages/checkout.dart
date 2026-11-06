import 'package:babli_fashion/common/bloc/button/button_state_cubit.dart';
import 'package:babli_fashion/common/helper/cart/cart.dart';
import 'package:babli_fashion/common/helper/product/price_format.dart';
import 'package:babli_fashion/common/widgets/button/basic_reactive_button.dart';
import 'package:babli_fashion/common/widgets/ui/app_ui.dart';
import 'package:babli_fashion/core/configs/theme/theme_extensions.dart';
import 'package:babli_fashion/data/order/models/order_registration_req.dart';
import 'package:babli_fashion/domain/order/usecases/order_registration.dart';
import 'package:babli_fashion/presentation/cart/pages/order_placed.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../../../common/bloc/button/button_state.dart';
import '../../../common/helper/navigator/app_navigator.dart';
import '../../../common/widgets/appbar/app_bar.dart';
import '../../../domain/order/entities/product_ordered.dart';

class CheckOutPage extends StatelessWidget {
  final List<ProductOrderedEntity> products;
   CheckOutPage({
     required this.products,
     super.key
   });

  final TextEditingController _addressCon = TextEditingController();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: const BasicAppbar(
        title: Text(
          'Checkout'
        ),
      ),
      body: BlocProvider(
        create: (context) => ButtonStateCubit(),
        child: BlocListener < ButtonStateCubit, ButtonState > (
          listener: (context, state) {
            if (state is ButtonSuccessState) {
              AppNavigator.pushAndRemove(context,const OrderPlacedPage());
            }
            if (state is ButtonFailureState) {
              var snackbar = SnackBar(content: Text(state.errorMessage), behavior: SnackBarBehavior.floating, );
              ScaffoldMessenger.of(context).showSnackBar(snackbar);
            }
          },
          child: Builder(
            builder: (context) {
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
                          _sectionTitle(context, 'Order summary'),
                          const SizedBox(height: 10),
                          _summary(context),
                        ],
                      ),
                    ),
                  ),
                  SafeArea(
                    top: false,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                      child: BasicReactiveButton(
                        content: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              'Place Order',
                              style: TextStyle(
                                color: context.palette.onPrimary,
                                fontWeight: FontWeight.w500,
                                fontSize: 16
                              ),
                            ),
                            Text(
                              PriceFormat.rupees(CartHelper.calculateCartTotal(products)),
                              style: TextStyle(
                                color: context.palette.onPrimary,
                                fontWeight: FontWeight.w700,
                                fontSize: 16
                              ),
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
                              totalPrice: CartHelper.calculateCartSubtotal(products),
                              shippingAddress: _addressCon.text
                            )
                          );
                        }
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

  Widget _summary(BuildContext context) {
    var palette = context.palette;
    Widget row(String label, String value, {bool total = false}) {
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

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      decoration: AppDecor.card(context),
      child: Column(
        children: [
          row('Items', '${products.length}'),
          row('Subtotal', PriceFormat.rupees(CartHelper.calculateCartSubtotal(products))),
          row('Shipping', PriceFormat.rupees(CartHelper.shippingCost)),
          Divider(height: 16, color: context.isDarkMode ? palette.border : palette.divider),
          row('Total', PriceFormat.rupees(CartHelper.calculateCartTotal(products)), total: true),
        ],
      ),
    );
  }
}
