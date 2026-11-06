import 'package:babli_fashion/common/widgets/appbar/app_bar.dart';
import 'package:babli_fashion/common/widgets/product/product_grid.dart';
import 'package:babli_fashion/common/widgets/ui/app_ui.dart';
import 'package:babli_fashion/domain/product/usecases/get_favorties_products.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../common/bloc/product/products_display_cubit.dart';
import '../../../common/bloc/product/products_display_state.dart';
import '../../../domain/product/entities/product.dart';
import '../../../service_locator.dart';

class MyFavoritesPage extends StatelessWidget {
  const MyFavoritesPage({this.embedded = false, super.key});

  /// True when shown as a tab of the home screen: no back button.
  final bool embedded;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: BasicAppbar(
        hideBack: embedded,
        title: const Text(
          'My Favorites'
        ),
      ),
      body: BlocProvider(
        create: (context) => ProductsDisplayCubit(useCase: sl<GetFavortiesProductsUseCase>())..displayProducts(),
        child: BlocBuilder<ProductsDisplayCubit,ProductsDisplayState>(
          builder: (context, state) {
            if (state is ProductsLoading){
              return const Center(
                child: CircularProgressIndicator(),
              );
            }
            if (state is ProductsLoaded) {
              if (state.products.isEmpty) {
                return const EmptyState(
                  icon: Icons.favorite_outline_rounded,
                  title: 'No favorites yet',
                  message: 'Tap the heart on a product to save it here.',
                );
              }
              return _products(state.products);
            }

            if (state is LoadProductsFailure){
              return const EmptyState(
                icon: Icons.error_outline_rounded,
                title: 'Please try again',
                message: "Your favorites couldn't be loaded right now.",
              );
            }

            return Container();
          },
        )
      ),
    );
  }

  Widget _products(List<ProductEntity> products) {
    return ProductGrid(products: products, padding: const EdgeInsets.fromLTRB(16, 4, 16, 24));
  }
}
