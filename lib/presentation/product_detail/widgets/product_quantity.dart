import 'package:babli_fashion/common/widgets/ui/app_ui.dart';
import 'package:babli_fashion/domain/product/entities/product.dart';
import 'package:babli_fashion/presentation/product_detail/bloc/product_quantity_cubit.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

/// "−  1  +" stepper in the product page's bottom bar.
class ProductQuantity extends StatelessWidget {
  final ProductEntity productEntity;
  const ProductQuantity({
    required this.productEntity,
    super.key
    });

  @override
  Widget build(BuildContext context) {
    return QuantityStepper(
      onDecrement: (){
        context.read<ProductQuantityCubit>().decrement();
      },
      onIncrement: (){
        context.read<ProductQuantityCubit>().increment();
      },
      value: BlocBuilder<ProductQuantityCubit,int>(
        builder: (context, state) => Text(
          state.toString(),
          semanticsLabel: 'Quantity $state',
        ),
      ),
    );
  }
}
