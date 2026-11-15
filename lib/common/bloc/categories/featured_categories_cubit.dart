import 'package:babli_fashion/domain/category/entity/featured_categories.dart';
import 'package:babli_fashion/domain/category/usecases/get_categories.dart';
import 'package:babli_fashion/service_locator.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

/// The home's featured categories section settings; null while loading.
/// When they can't be read the default section shows (the top-level
/// categories under "Shop by Category").
class FeaturedCategoriesCubit extends Cubit<FeaturedCategoriesEntity ?> {

  FeaturedCategoriesCubit() : super(null);

  Future<void> load() async {
    var result = await sl<GetFeaturedCategoriesUseCase>().call();
    if (isClosed) return;
    emit(result.fold(
      (error) => const FeaturedCategoriesEntity(),
      (settings) => settings is FeaturedCategoriesEntity ? settings : const FeaturedCategoriesEntity(),
    ));
  }
}
