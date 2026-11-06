import 'package:babli_fashion/common/widgets/appbar/app_bar.dart';
import 'package:babli_fashion/common/widgets/ui/app_ui.dart';
import 'package:babli_fashion/core/configs/theme/theme_extensions.dart';
import 'package:babli_fashion/presentation/cart/bloc/cart_products_display_cubit.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../../../core/configs/assets/app_vectors.dart';
import '../../../domain/order/entities/product_ordered.dart';
import '../bloc/cart_products_display_state.dart';
import '../widgets/checkout.dart';
import '../widgets/product_ordered_card.dart';

class CartPage extends StatelessWidget {
  const CartPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: const BasicAppbar(
        title: Text(
          'My Cart'
        ),
      ),
      body: BlocProvider(
        create: (context) => CartProductsDisplayCubit()..displayCartProducts(),
        child: BlocBuilder<CartProductsDisplayCubit,CartProductsDisplayState>(
          builder: (context, state) {
            if (state is CartProductsLoading){
              return const Center(
                child: CircularProgressIndicator()
              );
            }
            if (state is CartProductsLoaded) {
              return state.products.isEmpty ? _cartIsEmpty() : Column(
                children: [
                  Expanded(child: _products(context, state.products)),
                  Checkout(products: state.products,)
                ],
              );
            }
            if (state is LoadCartProductsFailure) {
              return EmptyState(
                icon: Icons.error_outline_rounded,
                title: "Couldn't load your cart",
                message: state.errorMessage,
              );
            }
            return Container();
          },
        ) ,
      ),
    );
  }

  Widget _products(BuildContext context, List<ProductOrderedEntity> products) {
    var palette = context.palette;
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
      itemBuilder: (context, index) {
        if (index == 0) {
          return Row(
            children: [
              Icon(Icons.shopping_bag_outlined, size: 18, color: palette.iconMuted),
              const SizedBox(width: 6),
              Text(
                '${products.length} ${products.length == 1 ? 'Item' : 'Items'}',
                style: TextStyle(fontSize: 14, color: palette.textMuted),
              ),
            ],
          );
        }
        return ProductOrderedCard(
          productOrderedEntity: products[index - 1] ,
        );
      },
      separatorBuilder: (context, index) => SizedBox(height: index == 0 ? 14 : 12,),
      itemCount: products.length + 1
    );
  }

  Widget _cartIsEmpty() {
    return EmptyState(
      art: SvgPicture.asset(
        AppVectors.cartBag,
        height: 120,
      ),
      title: 'Your cart is empty',
      message: 'Products you add to your cart will show up here.',
    );
  }
}
