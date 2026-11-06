import 'package:babli_fashion/common/helper/images/image_display.dart';
import 'package:babli_fashion/common/helper/product/price_format.dart';
import 'package:babli_fashion/common/widgets/ui/app_ui.dart';
import 'package:babli_fashion/domain/order/entities/product_ordered.dart';
import 'package:babli_fashion/presentation/cart/bloc/cart_products_display_cubit.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/configs/theme/theme_extensions.dart';

/// A cart line: thumbnail, title, size and color, quantity, line total and
/// the remove button.
class ProductOrderedCard extends StatelessWidget {
  final ProductOrderedEntity productOrderedEntity;
  const ProductOrderedCard({
    required this.productOrderedEntity,
    super.key
    });

  @override
  Widget build(BuildContext context) {
    var palette = context.palette;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: AppDecor.card(context),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            height: 92,
            width: 92,
            decoration: BoxDecoration(
              color: palette.imageBackground,
              image: ImageDisplayHelper.productImage(productOrderedEntity.productImage, fit: BoxFit.cover),
              borderRadius: BorderRadius.circular(12)
            ),
            child: ImageDisplayHelper.placeholder(context, productOrderedEntity.productImage, size: 24),
          ),
          const SizedBox(width: 14, ),
          Expanded(
            child: SizedBox(
              height: 92,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    productOrderedEntity.productTitle,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontWeight: FontWeight.w500,
                      fontSize: 15,
                      height: 1.25,
                      color: palette.textEmphasis
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Size ${productOrderedEntity.productSize}  ·  ${productOrderedEntity.productColor}  ·  Qty ${productOrderedEntity.productQuantity}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: palette.textMuted, fontSize: 12),
                  ),
                  const Spacer(),
                  Text(
                    PriceFormat.rupees(productOrderedEntity.totalPrice),
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 16,
                      color: palette.textEmphasis
                    ),
                  ),
                ],
              ),
            ),
          ),
          IconButton(
            tooltip: 'Remove from cart',
            onPressed: () {
              context.read<CartProductsDisplayCubit>().removeProduct(productOrderedEntity);
            },
            icon: Icon(Icons.delete_outline_rounded, color: palette.danger, size: 22),
          ),
        ],
      ),
    );
  }
}
