import 'package:babli_fashion/common/widgets/ui/app_ui.dart';
import 'package:babli_fashion/domain/product/entities/product.dart';
import 'package:babli_fashion/presentation/product_detail/bloc/favorite_icon_cubit.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/configs/theme/theme_extensions.dart';

class FavoriteButton extends StatelessWidget {
  final ProductEntity productEntity;
  const FavoriteButton({
    required this.productEntity,
    super.key
    });

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<FavoriteIconCubit,bool>(
      builder: (context,state) => CircleIconButton(
        tooltip: state ? 'Remove from favorites' : 'Add to favorites',
        onPressed: () {
          context.read<FavoriteIconCubit>().onTap(productEntity);
        },
        icon: Icon(
          state ? Icons.favorite_rounded : Icons.favorite_outline_rounded,
          size: 20,
          color: state
            ? (context.isDarkMode ? context.palette.danger : context.palette.primary)
            : context.palette.icon
        ),
      ),
    );
  }
}
