import 'package:flutter/material.dart';

import 'categories.dart';
import 'header.dart';
import 'new_in.dart';
import 'promo_banners.dart';
import 'search_field.dart';
import 'top_selling.dart';

/// The store front: greeting, search, banners, categories, Top Selling and
/// New In.
class HomeTab extends StatelessWidget {
  const HomeTab({super.key});

  @override
  Widget build(BuildContext context) {
    return const SafeArea(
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
            SizedBox(height: 28,),
            TopSelling(),
            SizedBox(height: 28,),
            NewIn()
          ],
        ),
      ),
    );
  }
}
