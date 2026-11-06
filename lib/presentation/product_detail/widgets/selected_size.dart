import 'package:babli_fashion/core/configs/theme/theme_extensions.dart';
import 'package:babli_fashion/domain/product/entities/product.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../bloc/product_size_selection_cubit.dart';

/// "Size" with every size as a chip; the selected one is filled.
class SelectedSize extends StatelessWidget {
  final ProductEntity productEntity;
  const SelectedSize({
    required this.productEntity,
    super.key
    });

  @override
  Widget build(BuildContext context) {
    var palette = context.palette;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: BlocBuilder<ProductSizeSelectionCubit,int>(
        builder: (context, selected) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Size',
              style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16, color: palette.textEmphasis),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                for (var index = 0; index < productEntity.sizes.length; index++)
                  _chip(context, index, index == selected),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _chip(BuildContext context, int index, bool isSelected) {
    var palette = context.palette;
    return Semantics(
      selected: isSelected,
      button: true,
      child: Material(
        color: isSelected ? palette.primary : palette.card,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: isSelected ? palette.primary : (context.isDarkMode ? palette.border : palette.divider)),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: (){
            context.read<ProductSizeSelectionCubit>().itemSelection(index);
          },
          child: ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 52, minHeight: 44),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              child: Text(
                productEntity.sizes[index],
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontWeight: FontWeight.w500,
                  fontSize: 14,
                  color: isSelected ? palette.onPrimary : palette.textEmphasis,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
