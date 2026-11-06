import 'package:babli_fashion/common/helper/navigator/app_navigator.dart';
import 'package:babli_fashion/domain/product/entities/product.dart';
import 'package:babli_fashion/presentation/product_detail/pages/product_detail.dart';
import 'package:flutter/material.dart';

import '../../../core/configs/theme/theme_extensions.dart';
import '../../helper/images/image_display.dart';
import '../ui/app_ui.dart';

/// Product tile used by the home rows and the product grids: a rounded
/// image on a lavender background (with the discount badge), the title and
/// the price. The image takes the space the list or grid leaves above the
/// text, so the card fits both.
class ProductCard extends StatelessWidget {
  final ProductEntity productEntity;
  const ProductCard({
    required this.productEntity,
    super.key
  });

  /// Height of the title and price below the image.
  static const textHeight = 58.0;

  /// First photo, or '' for a product without photos.
  String get _cover => productEntity.images.isEmpty ? '' : productEntity.images.first;

  @override
  Widget build(BuildContext context) {
    var palette = context.palette;
    return Semantics(
      button: true,
      label: productEntity.title,
      child: GestureDetector(
        onTap: (){
          AppNavigator.push(context, ProductDetailPage(productEntity: productEntity,));
        },
        child: SizedBox(
          width: 160,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Container(
                  width: double.infinity,
                  decoration: BoxDecoration(
                    color: palette.imageBackground,
                    image: ImageDisplayHelper.productImage(_cover, fit: BoxFit.cover),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: palette.divider),
                  ),
                  child: Stack(
                    children: [
                      if (ImageDisplayHelper.placeholder(context, _cover, size: 40) case var placeholder?)
                        Positioned.fill(child: placeholder),
                      Positioned(
                        top: 8,
                        left: 8,
                        child: DiscountBadge(
                          price: productEntity.price,
                          discountedPrice: productEntity.discountedPrice,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              SizedBox(
                height: textHeight,
                child: Padding(
                  padding: const EdgeInsets.only(top: 8, left: 2, right: 2),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        productEntity.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                          color: palette.textEmphasis
                        ),
                      ),
                      const SizedBox(height: 4),
                      PriceLabel(
                        price: productEntity.price,
                        discountedPrice: productEntity.discountedPrice,
                        fontSize: 14,
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
