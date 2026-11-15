import 'package:babli_fashion/common/bloc/categories/categories_display_cubit.dart';
import 'package:babli_fashion/common/bloc/categories/featured_categories_cubit.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import 'categories.dart';
import 'featured_categories.dart';
import 'header.dart';
import 'new_in.dart';
import 'promo_banners.dart';
import 'search_field.dart';
import 'top_selling.dart';

/// The store front: greeting, search, banners, categories, the featured
/// categories section (e.g. "Shop by School"), Top Selling and New In.
class HomeTab extends StatelessWidget {
  const HomeTab({super.key});

  @override
  Widget build(BuildContext context) {
    return MultiBlocProvider(
      // One categories read for the category row and the featured section.
      providers: [
        BlocProvider(create: (context) => CategoriesDisplayCubit()..displayCategories()),
        BlocProvider(create: (context) => FeaturedCategoriesCubit()..load()),
      ],
      child: const SafeArea(
        bottom: false,
        child: SingleChildScrollView(
          padding: EdgeInsets.only(bottom: 32),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Header(),
              SizedBox(height: 20,),
              SearchField(),
              PromoBanners(),
              SizedBox(height: 28,),
              Categories(),
              FeaturedCategories(),
              SizedBox(height: 28,),
              TopSelling(),
              SizedBox(height: 28,),
              NewIn()
            ],
          ),
        ),
      ),
    );
  }
}
