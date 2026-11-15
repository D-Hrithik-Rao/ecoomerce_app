import 'package:babli_fashion/common/bloc/categories/categories_display_cubit.dart';
import 'package:babli_fashion/common/bloc/categories/categories_display_state.dart';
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

/// Products of a category, with its subcategories as chips ("All" first).
/// Opened with a subcategory (e.g. from a banner), it shows the parent
/// category's products with that subcategory chosen.
class CategoryProductsPage extends StatefulWidget {
  final CategoryEntity categoryEntity;
  const CategoryProductsPage({
    required this.categoryEntity,
    super.key});

  @override
  State<CategoryProductsPage> createState() => _CategoryProductsPageState();
}

class _CategoryProductsPageState extends State<CategoryProductsPage> {
  late String _subcategoryId = widget.categoryEntity.isSubcategory ? widget.categoryEntity.categoryId : '';

  /// Products are filed under the top-level category.
  String get _categoryId => widget.categoryEntity.isSubcategory
    ? widget.categoryEntity.parentId.trim()
    : widget.categoryEntity.categoryId;

  @override
  Widget build(BuildContext context) {
    return MultiBlocProvider(
      providers: [
        BlocProvider(
          create: (context) => ProductsDisplayCubit(useCase: sl<GetProductsByCategoryIdUseCase>())
            ..displayProducts(params: _categoryId),
        ),
        BlocProvider(create: (context) => CategoriesDisplayCubit()..displayCategories()),
      ],
      child: Scaffold(
        appBar: BasicAppbar(
          title: Text(widget.categoryEntity.title, maxLines: 1, overflow: TextOverflow.ellipsis),
        ),
        body: BlocBuilder<CategoriesDisplayCubit, CategoriesDisplayState>(
          builder: (context, categoriesState) {
            var subcategories = categoriesState is CategoriesLoaded
              ? categoriesState.childrenOf(_categoryId)
              : const <CategoryEntity>[];
            return BlocBuilder<ProductsDisplayCubit,ProductsDisplayState>(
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
                  // A chosen subcategory that is not listed (yet) still filters.
                  var products = _subcategoryId.isEmpty
                    ? state.products
                    : state.products.where((product) => product.subcategoryId == _subcategoryId).toList();
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (subcategories.isNotEmpty) _subcategoryChips(context, subcategories),
                      _categoryInfo(context, products),
                      Expanded(
                        child: products.isEmpty
                          ? const EmptyState(
                              icon: Icons.checkroom_outlined,
                              title: 'No products here yet',
                              message: 'Choose "All" to see every product of this category.',
                            )
                          : _products(products),
                      ),
                    ],
                  );
                }
                return Container();
              },
            );
          },
        ),
      ),
    );
  }

  Widget _subcategoryChips(BuildContext context, List<CategoryEntity> subcategories) {
    var chips = <(String, String)>[
      ('', 'All'),
      for (var category in subcategories) (category.categoryId, category.title.trim()),
    ];
    return SizedBox(
      height: 52,
      child: ListView.separated(
        key: const Key('subcategory-chips'),
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
        itemCount: chips.length,
        separatorBuilder: (context, index) => const SizedBox(width: 8),
        itemBuilder: (context, index) {
          var (id, label) = chips[index];
          return ChoiceChip(
            label: Text(label),
            selected: _subcategoryId == id,
            onSelected: (_) => setState(() => _subcategoryId = id),
          );
        },
      ),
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
