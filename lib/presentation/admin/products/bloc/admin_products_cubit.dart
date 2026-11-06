import 'dart:async';

import 'package:babli_fashion/domain/admin/usecases/admin_usecases.dart';
import 'package:babli_fashion/domain/product/entities/product.dart';
import 'package:babli_fashion/service_locator.dart';
import 'package:dartz/dartz.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../helpers/admin_catalog_sync.dart';
import '../helpers/describe_error.dart';
import 'admin_products_state.dart';

/// Products and categories for the admin Products section, plus the list
/// actions (archive/restore, delete, stock). Action methods return the
/// message to show: Left for errors, Right for success.
class AdminProductsCubit extends Cubit<AdminProductsState> {
  AdminProductsCubit() : super(AdminProductsLoading());

  int _productsRevision = -1;
  int _categoriesRevision = -1;

  bool get _isStale =>
    _productsRevision != AdminCatalogSync.products.value ||
    _categoriesRevision != AdminCatalogSync.categories.value;

  Future<void> load() async {
    emit(AdminProductsLoading());
    var error = await _fetch();
    if (isClosed) return;
    if (error != null) emit(AdminProductsLoadFailure(errorMessage: error));
  }

  /// Reloads while keeping the current list on screen. Returns an error
  /// message when the reload failed.
  Future<String?> refresh() async {
    var current = state;
    if (current is! AdminProductsLoaded) {
      await load();
      var latest = state;
      return latest is AdminProductsLoadFailure ? latest.errorMessage : null;
    }
    if (current.refreshing) return null;
    emit(current.copyWith(refreshing: true));
    var error = await _fetch();
    if (isClosed) return null;
    if (error != null) {
      var latest = state;
      if (latest is AdminProductsLoaded) emit(latest.copyWith(refreshing: false));
    }
    return error;
  }

  /// Refreshes in the background when another section changed the catalog
  /// since the last load.
  Future<void> refreshIfStale() async {
    if (state is AdminProductsLoaded && _isStale) await refresh();
  }

  /// Loads products and categories in parallel and emits the result.
  /// Returns an error message when the products could not be loaded.
  Future<String?> _fetch() async {
    var productsRevision = AdminCatalogSync.products.value;
    var categoriesRevision = AdminCatalogSync.categories.value;
    try {
      var (productsResult, categoriesResult) = await (
        sl<GetAdminProductsUseCase>().call(),
        sl<GetAdminCategoriesUseCase>().call(),
      ).wait;
      if (isClosed) return null;

      var productsError = productsResult.fold((error) => error, (_) => null);
      if (productsError != null) return productsError;

      var categories = List.of(categoriesResult.getOrElse(() => const []))
        ..sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
      var current = state;
      emit(AdminProductsLoaded(
        products: productsResult.getOrElse(() => const []),
        categories: categories,
        categoriesError: categoriesResult.fold((error) => error, (_) => null),
        busyIds: current is AdminProductsLoaded ? current.busyIds : const {},
      ));
      _productsRevision = productsRevision;
      _categoriesRevision = categoriesRevision;
      return null;
    } catch (e) {
      return 'Could not load products: ${describeAsyncError(e)}';
    }
  }

  Future<Either<String, String>> setArchived(ProductEntity product, bool archived) async {
    if (!_begin(product.productId)) return const Left('This product is already being updated.');
    Either<String, ProductEntity> result;
    try {
      result = await sl<SetProductArchivedUseCase>().call(
        params: SetProductArchivedParams(product: product, archived: archived),
      );
    } catch (e) {
      result = Left('Could not update the product: $e');
    }
    if (isClosed) return const Right('');
    return result.fold(
      (error) {
        _end(product.productId);
        return Left(error);
      },
      (updated) {
        _replace(updated);
        _markProductsChanged();
        return Right(archived
          ? '"${_name(updated)}" is archived and hidden from the store. You can restore it at any time.'
          : '"${_name(updated)}" is back in the store.');
      },
    );
  }

  Future<Either<String, String>> deleteProduct(ProductEntity product) async {
    if (!_begin(product.productId)) return const Left('This product is already being updated.');
    Either<String, String> result;
    try {
      result = await sl<DeleteProductUseCase>().call(params: product);
    } catch (e) {
      result = Left('Could not delete the product: $e');
    }
    if (isClosed) return const Right('');
    return result.fold(
      (error) {
        _end(product.productId);
        return Left(error);
      },
      (message) {
        _remove(product.productId);
        _markProductsChanged();
        // Show the repository's message when it is a sentence (e.g. a note
        // about images that could not be removed), otherwise our own.
        var text = message.trim();
        return Right(text.contains(' ') ? text : '"${_name(product)}" was deleted.');
      },
    );
  }

  /// Sets the tracked stock; `null` stops tracking.
  Future<Either<String, String>> updateStock(ProductEntity product, int ? stock) async {
    if (!_begin(product.productId)) return const Left('This product is already being updated.');
    Either<String, ProductEntity> result;
    try {
      result = await sl<UpdateProductStockUseCase>().call(
        params: UpdateProductStockParams(product: product, stock: stock),
      );
    } catch (e) {
      result = Left('Could not update the stock: $e');
    }
    if (isClosed) return const Right('');
    return result.fold(
      (error) {
        _end(product.productId);
        return Left(error);
      },
      (updated) {
        _replace(updated);
        return Right(stock == null
          ? 'Stopped tracking stock for "${_name(updated)}".'
          : 'Stock for "${_name(updated)}" set to $stock.');
      },
    );
  }

  String _name(ProductEntity product) =>
    product.title.trim().isEmpty ? 'Untitled product' : product.title.trim();

  bool _begin(String productId) {
    var current = state;
    if (current is! AdminProductsLoaded || current.busyIds.contains(productId)) return false;
    emit(current.copyWith(busyIds: {...current.busyIds, productId}));
    return true;
  }

  void _end(String productId) {
    var current = state;
    if (current is! AdminProductsLoaded) return;
    emit(current.copyWith(busyIds: {...current.busyIds}..remove(productId)));
  }

  void _replace(ProductEntity updated) {
    var current = state;
    if (current is! AdminProductsLoaded) return;
    emit(current.copyWith(
      products: [
        for (var product in current.products)
          product.productId == updated.productId ? updated : product,
      ],
      busyIds: {...current.busyIds}..remove(updated.productId),
    ));
  }

  void _remove(String productId) {
    var current = state;
    if (current is! AdminProductsLoaded) return;
    emit(current.copyWith(
      products: current.products.where((product) => product.productId != productId).toList(),
      busyIds: {...current.busyIds}..remove(productId),
    ));
  }

  void _markProductsChanged() {
    var upToDate = _productsRevision == AdminCatalogSync.products.value;
    AdminCatalogSync.productsChanged();
    // Our own change is already applied to the list.
    if (upToDate) _productsRevision = AdminCatalogSync.products.value;
  }
}
