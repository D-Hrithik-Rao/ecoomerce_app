import 'package:babli_fashion/common/bloc/button/button_state_cubit.dart';
import 'package:babli_fashion/common/helper/navigator/app_navigator.dart';
import 'package:babli_fashion/common/widgets/appbar/app_bar.dart';
import 'package:babli_fashion/core/configs/theme/theme_extensions.dart';
import 'package:babli_fashion/domain/product/entities/product.dart';
import 'package:babli_fashion/presentation/product_detail/bloc/favorite_icon_cubit.dart';
import 'package:babli_fashion/presentation/product_detail/bloc/product_color_selection_cubit.dart';
import 'package:babli_fashion/presentation/product_detail/bloc/product_quantity_cubit.dart';
import 'package:babli_fashion/presentation/product_detail/bloc/product_size_selection_cubit.dart';
import 'package:babli_fashion/presentation/product_detail/widgets/add_to_bag.dart';
import 'package:babli_fashion/presentation/try_on/pages/try_on.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../widgets/favorite_button.dart';
import '../widgets/selected_color.dart';
import '../widgets/product_images.dart';
import '../widgets/product_price.dart';
import '../widgets/product_quantity.dart';
import '../widgets/product_title.dart';
import '../widgets/selected_size.dart';

class ProductDetailPage extends StatelessWidget {
  final ProductEntity productEntity;
  const ProductDetailPage({
    required this.productEntity,
    super.key
    });

  @override
  Widget build(BuildContext context) {
    return MultiBlocProvider(
      providers: [
        BlocProvider(create: (context) => ProductQuantityCubit()),
        BlocProvider(create: (context) => ProductColorSelectionCubit()),
        BlocProvider(create: (context) => ProductSizeSelectionCubit()),
        BlocProvider(create: (context) => ButtonStateCubit()),
        BlocProvider(create: (context) => FavoriteIconCubit()..isFavorite(productEntity.productId))
      ],
      child: Scaffold(
        appBar: BasicAppbar(
          hideBack: false,
          action: FavoriteButton(
            productEntity: productEntity,
          ),
         ),
          bottomNavigationBar: _bottomBar(context),
          body: SingleChildScrollView(
            padding: const EdgeInsets.only(bottom: 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ProductImages(productEntity: productEntity, ),
                const SizedBox(height: 20, ),
                ProductTitle(productEntity: productEntity, ),
                const SizedBox(height: 8, ),
                ProductPrice(productEntity: productEntity, ),
                if (productEntity.hasTryOn) ...[
                  const SizedBox(height: 16, ),
                  _tryOnButton(context),
                ],
                const SizedBox(height: 24, ),
                SelectedColor(productEntity: productEntity, ),
                const SizedBox(height: 20, ),
                SelectedSize(productEntity: productEntity, ),
                if (productEntity.description.trim().isNotEmpty) ...[
                  const SizedBox(height: 24, ),
                  _description(context),
                ],
              ],
            ),
          ),
      ),
    );
  }

  /// Opens the try-on screen; shown only for products with a try-on image.
  Widget _tryOnButton(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: SizedBox(
        width: double.infinity,
        height: 48,
        child: OutlinedButton.icon(
          key: const Key('try-on-button'),
          onPressed: () => AppNavigator.push(context, TryOnPage(product: productEntity)),
          icon: const Icon(Icons.checkroom_rounded),
          label: const Text('Try it on'),
        ),
      ),
    );
  }

  Widget _description(BuildContext context) {
    var palette = context.palette;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Description',
            style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16, color: palette.textEmphasis),
          ),
          const SizedBox(height: 8),
          Text(
            productEntity.description.trim(),
            style: TextStyle(
              color: palette.textMuted,
              fontSize: 14,
              height: 1.5
            ),
          ),
        ],
      ),
    );
  }

  /// Quantity stepper and the Add to Cart button, pinned to the bottom.
  Widget _bottomBar(BuildContext context) {
    var palette = context.palette;
    return Container(
      decoration: BoxDecoration(
        color: palette.background,
        border: Border(top: BorderSide(color: palette.divider)),
        boxShadow: [BoxShadow(color: palette.shadow, blurRadius: 16, offset: const Offset(0, -2))],
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
          child: Row(
            children: [
              ProductQuantity(productEntity: productEntity,),
              const SizedBox(width: 12),
              Expanded(child: AddToBag(productEntity: productEntity,)),
            ],
          ),
        ),
      ),
    );
  }
}
