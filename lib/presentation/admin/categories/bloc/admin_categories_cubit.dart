import 'dart:async';

import 'package:babli_fashion/domain/admin/usecases/admin_usecases.dart';
import 'package:babli_fashion/domain/category/entity/category.dart';
import 'package:babli_fashion/presentation/admin/products/helpers/admin_catalog_sync.dart';
import 'package:babli_fashion/presentation/admin/products/helpers/describe_error.dart';
import 'package:babli_fashion/service_locator.dart';
import 'package:dartz/dartz.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import 'admin_categories_state.dart';

/// Categories for the admin Categories section, with the number of products
/// using each one (from the products list).
class AdminCategoriesCubit extends Cubit<AdminCategoriesState> {
  AdminCategoriesCubit() : super(AdminCategoriesLoading());

  int _productsRevision = -1;
  int _categoriesRevision = -1;

  bool get _isStale =>
    _productsRevision != AdminCatalogSync.products.value ||
    _categoriesRevision != AdminCatalogSync.categories.value;

  Future<void> load() async {
    emit(AdminCategoriesLoading());
    var error = await _fetch();
    if (isClosed) return;
    if (error != null) emit(AdminCategoriesLoadFailure(errorMessage: error));
  }

  /// Reloads while keeping the current list on screen. Returns an error
  /// message when the reload failed.
  Future<String?> refresh() async {
    var current = state;
    if (current is! AdminCategoriesLoaded) {
      await load();
      var latest = state;
      return latest is AdminCategoriesLoadFailure ? latest.errorMessage : null;
    }
    if (current.refreshing) return null;
    emit(current.copyWith(refreshing: true));
    var error = await _fetch();
    if (isClosed) return null;
    if (error != null) {
      var latest = state;
      if (latest is AdminCategoriesLoaded) emit(latest.copyWith(refreshing: false));
    }
    return error;
  }

  /// Refreshes in the background when products or categories changed
  /// elsewhere since the last load.
  Future<void> refreshIfStale() async {
    if (state is AdminCategoriesLoaded && _isStale) await refresh();
  }

  Future<String?> _fetch() async {
    var productsRevision = AdminCatalogSync.products.value;
    var categoriesRevision = AdminCatalogSync.categories.value;
    try {
      var (categoriesResult, productsResult) = await (
        sl<GetAdminCategoriesUseCase>().call(),
        sl<GetAdminProductsUseCase>().call(),
      ).wait;
      if (isClosed) return null;

      var categoriesError = categoriesResult.fold((error) => error, (_) => null);
      if (categoriesError != null) return categoriesError;

      var sorted = List.of(categoriesResult.getOrElse(() => const []))
        ..sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
      // Each category followed by its subcategories.
      var categories = [
        for (var category in CategoryTree.topLevel(sorted)) ...[
          category,
          ...CategoryTree.childrenOf(category.categoryId, sorted),
        ],
      ];
      var products = productsResult.getOrElse(() => const []);
      var counts = <String, int>{};
      var archived = <String, int>{};
      // A category counts the products of its subcategories too (they are
      // filed under it).
      for (var product in products) {
        for (var id in {product.categoryId, if (product.subcategoryId.trim().isNotEmpty) product.subcategoryId}) {
          counts[id] = (counts[id] ?? 0) + 1;
          if (product.archived) archived[id] = (archived[id] ?? 0) + 1;
        }
      }

      var current = state;
      emit(AdminCategoriesLoaded(
        categories: categories,
        productCounts: counts,
        archivedCounts: archived,
        totalProducts: products.length,
        countsError: productsResult.fold((error) => error, (_) => null),
        busyIds: current is AdminCategoriesLoaded ? current.busyIds : const {},
      ));
      _productsRevision = productsRevision;
      _categoriesRevision = categoriesRevision;
      return null;
    } catch (e) {
      return 'Could not load categories: ${describeAsyncError(e)}';
    }
  }

  Future<Either<String, String>> deleteCategory(CategoryEntity category) async {
    var id = category.categoryId;
    var current = state;
    if (current is! AdminCategoriesLoaded || current.busyIds.contains(id)) {
      return const Left('This category is already being updated.');
    }
    emit(current.copyWith(busyIds: {...current.busyIds, id}));

    Either<String, String> result;
    try {
      result = await sl<DeleteCategoryUseCase>().call(params: category);
    } catch (e) {
      result = Left('Could not delete the category: $e');
    }
    if (isClosed) return const Right('');

    var latest = state;
    if (latest is! AdminCategoriesLoaded) return result;
    return result.fold(
      (error) {
        emit(latest.copyWith(busyIds: {...latest.busyIds}..remove(id)));
        return Left(error);
      },
      (message) {
        emit(latest.copyWith(
          categories: latest.categories.where((item) => item.categoryId != id).toList(),
          busyIds: {...latest.busyIds}..remove(id),
        ));
        var upToDate = _categoriesRevision == AdminCatalogSync.categories.value;
        AdminCatalogSync.categoriesChanged();
        if (upToDate) _categoriesRevision = AdminCatalogSync.categories.value;
        // Show the repository's message when it is a sentence, otherwise our own.
        var text = message.trim();
        var name = category.title.trim().isEmpty ? 'The category' : '"${category.title.trim()}"';
        return Right(text.contains(' ') ? text : '$name was deleted.');
      },
    );
  }
}
