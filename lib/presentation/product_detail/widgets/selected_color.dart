import 'package:babli_fashion/core/configs/theme/theme_extensions.dart';
import 'package:babli_fashion/domain/product/entities/product.dart';
import 'package:babli_fashion/presentation/product_detail/bloc/product_color_selection_cubit.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

/// "Color: Black" with a swatch per color; the selected one gets a ring.
class SelectedColor extends StatelessWidget {
  final ProductEntity productEntity;
  const SelectedColor({
    required this.productEntity,
    super.key
    });

  @override
  Widget build(BuildContext context) {
    var palette = context.palette;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: BlocBuilder<ProductColorSelectionCubit,int>(
        builder: (context, selected) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text.rich(
              TextSpan(
                text: 'Color',
                style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16, color: palette.textEmphasis),
                children: [
                  TextSpan(
                    text: '  ${productEntity.colors[selected].title}',
                    style: TextStyle(fontWeight: FontWeight.w400, fontSize: 14, color: palette.textMuted),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                for (var index = 0; index < productEntity.colors.length; index++)
                  _swatch(context, index, index == selected),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _swatch(BuildContext context, int index, bool isSelected) {
    var palette = context.palette;
    var color = productEntity.colors[index];
    var ring = context.isDarkMode ? palette.textEmphasis : palette.primary;
    return Semantics(
      label: color.title,
      selected: isSelected,
      button: true,
      child: Tooltip(
        message: color.title,
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: (){
            context.read<ProductColorSelectionCubit>().itemSelection(index);
          },
          child: Container(
            height: 44,
            width: 44,
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: isSelected ? ring : Colors.transparent, width: 2),
            ),
            child: Container(
              decoration: BoxDecoration(
                color: Color.fromRGBO(color.rgb[0], color.rgb[1], color.rgb[2], 1),
                shape: BoxShape.circle,
                border: Border.all(color: palette.outlineStrong.withValues(alpha: 0.5)),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
