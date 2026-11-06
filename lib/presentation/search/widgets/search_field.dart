import 'package:babli_fashion/common/bloc/product/products_display_cubit.dart';
import 'package:babli_fashion/core/configs/assets/app_vectors.dart';
import 'package:babli_fashion/core/configs/theme/theme_extensions.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_svg/flutter_svg.dart';

class SearchField extends StatelessWidget {
  SearchField({super.key});

  final TextEditingController textEditingController = TextEditingController();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(
        left: 4,
        right: 8
      ),
      child: TextField(
        controller: textEditingController,
        textInputAction: TextInputAction.search,
        onChanged: (value){
          if (value.isEmpty) {
            context.read<ProductsDisplayCubit>().displayInitial();
          } else {
            context.read<ProductsDisplayCubit>().displayProducts(params: value);
          }
        },
        style: TextStyle(fontSize: 15, color: context.palette.textEmphasis),
        decoration: InputDecoration(
          isDense: true,
          contentPadding: const EdgeInsets.symmetric(vertical: 14),
          prefixIcon:  SvgPicture.asset(
              AppVectors.search,
              fit: BoxFit.none,
              colorFilter: ColorFilter.mode(context.palette.iconMuted, BlendMode.srcIn),
          ),
          hintText: 'Search for products...'
        ),
      ),
    );
  }
}
