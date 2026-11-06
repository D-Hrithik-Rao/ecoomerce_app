import 'package:babli_fashion/common/bloc/product/products_display_cubit.dart';
import 'package:babli_fashion/common/widgets/appbar/app_bar.dart';
import 'package:babli_fashion/common/widgets/product/product_grid.dart';
import 'package:babli_fashion/common/widgets/ui/app_ui.dart';
import 'package:babli_fashion/core/configs/theme/theme_extensions.dart';
import 'package:babli_fashion/domain/category/entity/category.dart';
import 'package:babli_fashion/domain/product/usecases/get_products_by_category_id.dart';
import 'package:babli_fashion/service_locator.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../common/bloc/product/products_display_state.dart';
import '../../../domain/product/entities/product.dart';

class CategoryProductsPage extends StatelessWidget {
  final CategoryEntity categoryEntity;
  const CategoryProductsPage({
    required this.categoryEntity,
    super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: BasicAppbar(
        title: Text(categoryEntity.title, maxLines: 1, overflow: TextOverflow.ellipsis),
      ),
      body: BlocProvider(
        create: (context) => ProductsDisplayCubit(useCase: sl<GetProductsByCategoryIdUseCase>())..displayProducts(params: categoryEntity.categoryId),
        child: BlocBuilder<ProductsDisplayCubit,ProductsDisplayState>(
          builder: (context, state) {
            if (state is ProductsLoading){
              return const Center(child: CircularProgressIndicator());
            }
            if (state is ProductsLoaded) {
              if (state.products.isEmpty) {
                return const EmptyState(
                  icon: Icons.checkroom_outlined,
                  title: 'No products yet',
                  message: 'New products in this category will show up here.',
                );
              }
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _categoryInfo(context, state.products),
                  Expanded(child: _products(state.products))
                ],
              );
            }
            return Container();
          },
        )
      ) ,
    );
  }

  Widget _categoryInfo(BuildContext context, List<ProductEntity> products) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
      child: Text(
        '${products.length} ${products.length == 1 ? 'product' : 'products'}',
        style: TextStyle(
          fontSize: 14,
          color: context.palette.textMuted
        ),
      ),
    );
  }

  Widget _products(List<ProductEntity> products) {
    return ProductGrid(products: products);
  }
}
