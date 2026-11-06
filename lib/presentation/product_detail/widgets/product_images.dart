import 'package:babli_fashion/common/helper/images/image_display.dart';
import 'package:babli_fashion/core/configs/theme/theme_extensions.dart';
import 'package:babli_fashion/domain/product/entities/product.dart';
import 'package:flutter/material.dart';

/// Swipeable photo gallery on a rounded lavender panel, with a "1/5" counter.
class ProductImages extends StatefulWidget {
  final ProductEntity productEntity;
  const ProductImages({
    required this.productEntity,
    super.key
  });

  @override
  State<ProductImages> createState() => _ProductImagesState();
}

class _ProductImagesState extends State<ProductImages> {
  int _page = 0;

  @override
  Widget build(BuildContext context) {
    var palette = context.palette;
    var images = widget.productEntity.images;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(24),
        child: Container(
          height: 340,
          width: double.infinity,
          decoration: BoxDecoration(
            color: palette.imageBackground,
            border: Border.all(color: palette.divider),
            borderRadius: BorderRadius.circular(24),
          ),
          child: images.isEmpty
            // A product saved without photos.
            ? ImageDisplayHelper.placeholder(context, '', size: 56)
            : Stack(
                children: [
                  PageView.builder(
                    itemCount: images.length,
                    onPageChanged: (page) => setState(() => _page = page),
                    itemBuilder: (context, index) {
                      return Container(
                        decoration: BoxDecoration(
                          image: ImageDisplayHelper.productImage(images[index], fit: BoxFit.cover),
                        ),
                        child: ImageDisplayHelper.placeholder(context, images[index], size: 56),
                      );
                    },
                  ),
                  if (images.length > 1)
                    Positioned(
                      right: 12,
                      bottom: 12,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                        decoration: BoxDecoration(
                          color: palette.card.withValues(alpha: 0.92),
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(color: palette.divider),
                        ),
                        child: Text(
                          '${_page + 1}/${images.length}',
                          style: TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: palette.textEmphasis),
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
