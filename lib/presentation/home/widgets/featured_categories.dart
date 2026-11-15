import 'package:babli_fashion/common/bloc/categories/categories_display_cubit.dart';
import 'package:babli_fashion/common/bloc/categories/categories_display_state.dart';
import 'package:babli_fashion/common/bloc/categories/featured_categories_cubit.dart';
import 'package:babli_fashion/common/helper/images/image_display.dart';
import 'package:babli_fashion/common/helper/navigator/app_navigator.dart';
import 'package:babli_fashion/common/widgets/ui/app_ui.dart';
import 'package:babli_fashion/core/configs/theme/theme_extensions.dart';
import 'package:babli_fashion/domain/category/entity/category.dart';
import 'package:babli_fashion/domain/category/entity/featured_categories.dart';
import 'package:babli_fashion/presentation/category_products/pages/category_products.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

/// The home's featured categories section, e.g. "Shop by School": logo
/// cards of the categories the admin chose (top-level or subcategories; by
/// default the top-level ones). A tap opens the category. Shows nothing
/// when the admin hid it; adds its own space above when shown.
class FeaturedCategories extends StatelessWidget {
  const FeaturedCategories({super.key});

  static const double _cardWidth = 136;
  static const double _imageHeight = 104;

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<FeaturedCategoriesCubit, FeaturedCategoriesEntity ?>(
      builder: (context, settings) {
        return BlocBuilder<CategoriesDisplayCubit, CategoriesDisplayState>(
          builder: (context, state) {
            if (settings == null || state is CategoriesLoading) {
              return const Padding(padding: EdgeInsets.only(top: 28), child: SectionLoader(height: 180));
            }
            if (!settings.visible || state is! CategoriesLoaded) return const SizedBox.shrink();
            var categories = settings.resolve(state.all);
            if (categories.isEmpty) return const SizedBox.shrink();
            return Padding(
              key: const Key('featured-categories'),
              padding: const EdgeInsets.only(top: 28),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SectionHeader(title: settings.displayTitle),
                  const SizedBox(height: 14),
                  SizedBox(
                    height: _imageHeight + 72,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      itemCount: categories.length,
                      separatorBuilder: (context, index) => const SizedBox(width: 12),
                      itemBuilder: (context, index) => _card(context, categories[index]),
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  Widget _card(BuildContext context, CategoryEntity category) {
    var palette = context.palette;
    return SizedBox(
      width: _cardWidth,
      child: Material(
        color: Colors.transparent,
        child: Ink(
          decoration: AppDecor.card(context, radius: 14),
          child: InkWell(
            key: ValueKey('featured-category-${category.categoryId}'),
            borderRadius: BorderRadius.circular(14),
            onTap: () => AppNavigator.push(context, CategoryProductsPage(categoryEntity: category)),
            child: Padding(
              padding: const EdgeInsets.all(10),
              child: Column(
                children: [
                  Container(
                    height: _imageHeight,
                    width: double.infinity,
                    decoration: BoxDecoration(
                      color: palette.imageBackground,
                      borderRadius: BorderRadius.circular(10),
                      // Logos keep their shape: contain, not cover.
                      image: ImageDisplayHelper.categoryImage(category.image, fit: BoxFit.contain),
                    ),
                    child: ImageDisplayHelper.placeholder(context, category.image, size: 32),
                  ),
                  const SizedBox(height: 8),
                  Expanded(
                    child: Center(
                      child: Text(
                        category.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontWeight: FontWeight.w600,
                          fontSize: 13,
                          height: 1.25,
                          color: palette.textEmphasis,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
