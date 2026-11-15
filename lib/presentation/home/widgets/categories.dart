import 'package:babli_fashion/common/bloc/categories/categories_display_cubit.dart';
import 'package:babli_fashion/common/helper/images/image_display.dart';
import 'package:babli_fashion/common/helper/navigator/app_navigator.dart';
import 'package:babli_fashion/common/widgets/ui/app_ui.dart';
import 'package:babli_fashion/core/configs/theme/theme_extensions.dart';
import 'package:babli_fashion/presentation/all_categories/pages/all_categories.dart';
import 'package:babli_fashion/presentation/category_products/pages/category_products.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../common/bloc/categories/categories_display_state.dart';
import '../../../domain/category/entity/category.dart';

/// The home's row of top-level categories; a tap opens the category. Uses
/// the [CategoriesDisplayCubit] the home tab provides.
class Categories extends StatelessWidget {
  const Categories({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<CategoriesDisplayCubit,CategoriesDisplayState>(
      builder: (context, state) {
        if (state is CategoriesLoading) {
          return const SectionLoader(height: 110);
        }
        if (state is CategoriesLoaded) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _seaAll(context),
              const SizedBox(height: 14, ),
              _categories(state.categories)
            ],
          );
        }
        return Container();
      },
    );
  }

  Widget _seaAll(BuildContext context) {
    return SectionHeader(
      title: 'Categories',
      actionLabel: 'See All',
      onAction: (){
        AppNavigator.push(context, const AllCategoriesPage());
      },
    );
  }

  Widget _categories(List<CategoryEntity> categories) {
    return SizedBox(
      height: 96,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(
         horizontal: 16
       ),
        itemBuilder: (context,index) {
          var palette = context.palette;
          var category = categories[index];
          return SizedBox(
            width: 68,
            child: InkWell(
              key: ValueKey('home-category-${category.categoryId}'),
              borderRadius: BorderRadius.circular(12),
              onTap: () => AppNavigator.push(context, CategoryProductsPage(categoryEntity: category)),
              child: Column(
                children: [
                  Container(
                    height: 60,
                    width: 60,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: palette.imageBackground,
                      border: Border.all(color: palette.divider),
                      image: ImageDisplayHelper.categoryImage(category.image, fit: BoxFit.cover),
                    ),
                    child: ImageDisplayHelper.placeholder(context, category.image, size: 24),
                  ),
                  const SizedBox(height: 8,),
                  Text(
                    category.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontWeight: FontWeight.w500,
                      fontSize: 12,
                      color: palette.textEmphasis
                    ),
                  )
                ],
              ),
            ),
          );
        },
        separatorBuilder: (context, index) => const SizedBox(width: 12),
        itemCount: categories.length
      ),
    );
  }
}
