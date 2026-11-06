import 'package:babli_fashion/domain/product/entities/product.dart';
import 'package:flutter/material.dart';

import 'product_card.dart';

/// Two columns of product cards on phones, more on wider screens.
class ProductGrid extends StatelessWidget {
  final List<ProductEntity> products;
  final EdgeInsetsGeometry padding;
  final bool shrinkWrap;

  const ProductGrid({
    required this.products,
    this.padding = const EdgeInsets.all(16),
    this.shrinkWrap = false,
    super.key
  });

  @override
  Widget build(BuildContext context) {
    return GridView.builder(
      itemCount: products.length,
      padding: padding,
      shrinkWrap: shrinkWrap,
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 220,
        crossAxisSpacing: 14,
        mainAxisSpacing: 18,
        childAspectRatio: 0.68,
      ),
      itemBuilder: (BuildContext context, int index) {
        return ProductCard(productEntity: products[index]);
      },
    );
  }
}
