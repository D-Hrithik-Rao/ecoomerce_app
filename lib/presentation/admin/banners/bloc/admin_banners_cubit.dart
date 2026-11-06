import 'package:babli_fashion/domain/admin/usecases/banner_usecases.dart';
import 'package:babli_fashion/domain/banner/entity/banner.dart';
import 'package:babli_fashion/presentation/admin/products/helpers/describe_error.dart';
import 'package:babli_fashion/service_locator.dart';
import 'package:dartz/dartz.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

abstract class AdminBannersState {}

class AdminBannersLoading extends AdminBannersState {}

class AdminBannersLoaded extends AdminBannersState {
  /// In display order.
  final List<BannerEntity> banners;

  /// Banners with an update in progress.
  final Set<String> busyIds;
  final bool refreshing;

  AdminBannersLoaded({required this.banners, this.busyIds = const {}, this.refreshing = false});

  int get activeCount => banners.where((banner) => banner.active).length;

  AdminBannersLoaded copyWith({List<BannerEntity> ? banners, Set<String> ? busyIds, bool ? refreshing}) {
    return AdminBannersLoaded(
      banners: banners ?? this.banners,
      busyIds: busyIds ?? this.busyIds,
      refreshing: refreshing ?? this.refreshing,
    );
  }
}

class AdminBannersLoadFailure extends AdminBannersState {
  final String errorMessage;
  AdminBannersLoadFailure({required this.errorMessage});
}

/// The banners list of the admin "Home banners" screen.
class AdminBannersCubit extends Cubit<AdminBannersState> {
  AdminBannersCubit() : super(AdminBannersLoading());

  Future<void> load() async {
    emit(AdminBannersLoading());
    var error = await _fetch();
    if (isClosed) return;
    if (error != null) emit(AdminBannersLoadFailure(errorMessage: error));
  }

  /// Reloads while keeping the list on screen. Returns an error message when
  /// the reload failed.
  Future<String?> refresh() async {
    var current = state;
    if (current is! AdminBannersLoaded) {
      await load();
      var latest = state;
      return latest is AdminBannersLoadFailure ? latest.errorMessage : null;
    }
    if (current.refreshing) return null;
    emit(current.copyWith(refreshing: true));
    var error = await _fetch();
    if (isClosed) return null;
    if (error != null) {
      var latest = state;
      if (latest is AdminBannersLoaded) emit(latest.copyWith(refreshing: false));
    }
    return error;
  }

  Future<String?> _fetch() async {
    try {
      var result = await sl<GetAdminBannersUseCase>().call();
      if (isClosed) return null;
      return result.fold(
        (error) => error,
        (banners) {
          emit(AdminBannersLoaded(banners: banners));
          return null;
        },
      );
    } catch (e) {
      return 'Could not load the banners: ${describeAsyncError(e)}';
    }
  }

  /// Shows or hides [banner] in the store. Returns an error message on failure.
  Future<String?> setActive(BannerEntity banner, bool active) async {
    var current = state;
    if (current is! AdminBannersLoaded || current.busyIds.contains(banner.bannerId)) return null;
    emit(current.copyWith(busyIds: {...current.busyIds, banner.bannerId}));
    Either<String, BannerEntity> result;
    try {
      result = await sl<SetBannerActiveUseCase>().call(params: SetBannerActiveParams(banner: banner, active: active));
    } catch (e) {
      result = Left('Could not update the banner: $e');
    }
    if (isClosed) return null;
    var latest = state;
    if (latest is! AdminBannersLoaded) return null;
    var busy = {...latest.busyIds}..remove(banner.bannerId);
    return result.fold(
      (error) {
        emit(latest.copyWith(busyIds: busy));
        return error;
      },
      (updated) {
        emit(latest.copyWith(
          busyIds: busy,
          banners: [for (var item in latest.banners) item.bannerId == updated.bannerId ? updated : item],
        ));
        return null;
      },
    );
  }

  Future<Either<String, String>> delete(BannerEntity banner) async {
    var current = state;
    if (current is! AdminBannersLoaded || current.busyIds.contains(banner.bannerId)) {
      return const Left('This banner is already being updated.');
    }
    emit(current.copyWith(busyIds: {...current.busyIds, banner.bannerId}));
    Either<String, String> result;
    try {
      result = await sl<DeleteBannerUseCase>().call(params: banner);
    } catch (e) {
      result = Left('Could not delete the banner: $e');
    }
    if (isClosed) return result;
    var latest = state;
    if (latest is! AdminBannersLoaded) return result;
    var busy = {...latest.busyIds}..remove(banner.bannerId);
    result.fold(
      (_) => emit(latest.copyWith(busyIds: busy)),
      (_) => emit(latest.copyWith(
        busyIds: busy,
        banners: latest.banners.where((item) => item.bannerId != banner.bannerId).toList(),
      )),
    );
    return result;
  }
}
