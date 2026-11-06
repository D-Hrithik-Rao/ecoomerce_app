import 'package:babli_fashion/common/widgets/ui/app_ui.dart';
import 'package:babli_fashion/domain/product/entities/product.dart';
import 'package:flutter/material.dart';

class ProductPrice extends StatelessWidget {
  final ProductEntity productEntity;
  const ProductPrice({
    required this.productEntity,
    super.key
    });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Row(
        children: [
          Flexible(
            child: PriceLabel(
              price: productEntity.price,
              discountedPrice: productEntity.discountedPrice,
              fontSize: 22,
            ),
          ),
          const SizedBox(width: 10),
          DiscountBadge(
            price: productEntity.price,
            discountedPrice: productEntity.discountedPrice,
          ),
        ],
      ),
    );
  }
}
