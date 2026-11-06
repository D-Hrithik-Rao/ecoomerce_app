import 'package:babli_fashion/common/bloc/categories/categories_display_cubit.dart';
import 'package:babli_fashion/common/bloc/categories/categories_display_state.dart';
import 'package:babli_fashion/common/helper/navigator/app_navigator.dart';
import 'package:babli_fashion/common/widgets/appbar/app_bar.dart';
import 'package:babli_fashion/common/widgets/ui/app_ui.dart';
import 'package:babli_fashion/core/configs/theme/theme_extensions.dart';
import 'package:babli_fashion/presentation/category_products/pages/category_products.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../common/helper/images/image_display.dart';

class AllCategoriesPage extends StatelessWidget {
  const AllCategoriesPage({this.embedded = false, super.key});

  /// True when shown as a tab of the home screen: no back button.
  final bool embedded;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: BasicAppbar(
        hideBack: embedded,
        title: const Text('Categories'),
      ),
      body: BlocProvider(
        create: (context) => CategoriesDisplayCubit()..displayCategories(),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _shopByCategories(context),
            const SizedBox(height: 14,),
            Expanded(child: _categories())
          ],
        ),
      ),
    );
  }

  Widget _shopByCategories(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
      child: Text(
        'Shop by Categories',
        style: TextStyle(
          fontWeight: FontWeight.w700,
          fontSize: 22,
          color: context.palette.textEmphasis
        ),
      ),
    );
  }

  Widget _categories() {
    return BlocBuilder<CategoriesDisplayCubit,CategoriesDisplayState>(
      builder: (context, state) {
        if ( state is CategoriesLoading) {
          return const Center(
            child: CircularProgressIndicator()
          );
        }
        if (state is CategoriesLoaded) {
          if (state.categories.isEmpty) {
            return const EmptyState(icon: Icons.category_outlined, title: 'No categories yet');
          }
          return ListView.separated(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
            itemBuilder: (context, index) {
              var palette = context.palette;
              var category = state.categories[index];
              return Material(
                color: Colors.transparent,
                child: Ink(
                  decoration: AppDecor.card(context),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(16),
                    onTap: (){
                      AppNavigator.push(context, CategoryProductsPage(categoryEntity: category,));
                    },
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Row(
                        children: [
                          Container(
                            height: 52,
                            width: 52,
                            decoration: BoxDecoration(
                              color: palette.imageBackground,
                              shape: BoxShape.circle,
                              image: ImageDisplayHelper.categoryImage(category.image, fit: BoxFit.cover),
                            ),
                            child: ImageDisplayHelper.placeholder(context, category.image, size: 20),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Text(
                              category.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w500,
                                color: palette.textEmphasis
                              ),
                            ),
                          ),
                          Icon(Icons.chevron_right_rounded, color: palette.iconMuted),
                        ],
                      ),
                    ),
                  ),
                ),
              );
            },
            separatorBuilder: (context, index) => const SizedBox(height: 12,),
            itemCount: state.categories.length
          );
        }
        return Container();
      },
    );
  }
}
