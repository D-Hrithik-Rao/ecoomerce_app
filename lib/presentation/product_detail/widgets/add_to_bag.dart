import 'package:babli_fashion/common/bloc/button/button_state.dart';
import 'package:babli_fashion/common/bloc/button/button_state_cubit.dart';
import 'package:babli_fashion/common/helper/navigator/app_navigator.dart';
import 'package:babli_fashion/common/helper/product/price_format.dart';
import 'package:babli_fashion/common/helper/product/product_price.dart';
import 'package:babli_fashion/common/widgets/button/basic_reactive_button.dart';
import 'package:babli_fashion/core/configs/theme/theme_extensions.dart';
import 'package:babli_fashion/data/order/models/add_to_cart_req.dart';
import 'package:babli_fashion/domain/order/usecases/add_to_cart.dart';
import 'package:babli_fashion/domain/product/entities/product.dart';
import 'package:babli_fashion/presentation/cart/pages/cart.dart';
import 'package:babli_fashion/presentation/product_detail/bloc/product_color_selection_cubit.dart';
import 'package:babli_fashion/presentation/product_detail/bloc/product_quantity_cubit.dart';
import 'package:babli_fashion/presentation/product_detail/bloc/product_size_selection_cubit.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

class AddToBag extends StatelessWidget {
  final ProductEntity productEntity;
  const AddToBag({
    required this.productEntity,
    super.key
    });

  @override
  Widget build(BuildContext context) {
    return BlocListener<ButtonStateCubit,ButtonState>(
      listener: (context, state) {
        if (state is ButtonSuccessState) {
          AppNavigator.push(context, const CartPage());
        }
        if (state is ButtonFailureState) {
          var snackbar = SnackBar(content: Text(state.errorMessage),behavior: SnackBarBehavior.floating,);
          ScaffoldMessenger.of(context).showSnackBar(snackbar);
        }
      },
      child: BasicReactiveButton(
        onPressed: () {
          context.read<ButtonStateCubit>().execute(
            usecase: AddToCartUseCase(),
            params: AddToCartReq(
              productId: productEntity.productId,
              productTitle: productEntity.title,
              productQuantity: context.read<ProductQuantityCubit>().state,
              productColor: productEntity.colors[context.read<ProductColorSelectionCubit>().selectedIndex].title,
              productSize: productEntity.sizes[context.read<ProductSizeSelectionCubit>().selectedIndex],
              productPrice: productEntity.price.toDouble(),
              totalPrice: ProductPriceHelper.provideCurrentPrice(productEntity) * context.read<ProductQuantityCubit>().state,
              productImage: productEntity.images.isEmpty ? '' : productEntity.images[0],
              createdDate: DateTime.now().toString()
            )
         );
        },
        content: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.shopping_bag_outlined, size: 20, color: context.palette.onPrimary),
            const SizedBox(width: 8),
            Flexible(
              child: BlocBuilder<ProductQuantityCubit,int>(
                builder: (context, state) {
                  var price = ProductPriceHelper.provideCurrentPrice(productEntity) * state;
                  return Text(
                    'Add to Cart · ${PriceFormat.rupees(price)}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontWeight: FontWeight.w500,
                      color: context.palette.onPrimary,
                      fontSize: 15
                    ),
                  );
                },
              ),
            ),
          ],
        )
      ),
    );
 }
}
