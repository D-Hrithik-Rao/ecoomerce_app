import 'package:babli_fashion/common/widgets/appbar/app_bar.dart';
import 'package:babli_fashion/common/widgets/product/product_grid.dart';
import 'package:babli_fashion/common/widgets/ui/app_ui.dart';
import 'package:babli_fashion/core/configs/assets/app_vectors.dart';
import 'package:babli_fashion/domain/product/usecases/get_products_by_title.dart';
import 'package:babli_fashion/service_locator.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../../../common/bloc/product/products_display_cubit.dart';
import '../../../common/bloc/product/products_display_state.dart';
import '../../../domain/product/entities/product.dart';
import '../widgets/search_field.dart';

class SearchPage extends StatelessWidget {
  const SearchPage({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocProvider(
      create: (context) => ProductsDisplayCubit(useCase: sl<GetProductsByTitleUseCase>()),
      child: Scaffold(
        appBar: BasicAppbar(
          height: 72,
          title: SearchField()
        ),
        body: BlocBuilder<ProductsDisplayCubit,ProductsDisplayState>(
          builder: (context, state) {
            if (state is ProductsLoading){
              return const Center(child: CircularProgressIndicator());
            }
            if (state is ProductsLoaded) {
              return state.products.isEmpty ? _notFound() : _products(state.products);
            }
            return const EmptyState(
              icon: Icons.search_rounded,
              title: 'Find your next favorite',
              message: 'Search by product name.',
            );
          },
        ),
      ),
    );
  }

  Widget _notFound() {
    return EmptyState(
      art: SvgPicture.asset(
        AppVectors.notFound,
        height: 120,
      ),
      title: 'No matching products',
      message: "Sorry, we couldn't find any matching result for your search. Try another word.",
    );
  }

   Widget _products(List<ProductEntity> products) {
    return ProductGrid(products: products);
  }
}
