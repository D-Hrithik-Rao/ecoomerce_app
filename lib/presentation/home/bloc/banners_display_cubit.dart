import 'package:babli_fashion/domain/banner/entity/banner.dart';
import 'package:babli_fashion/domain/banner/usecases/get_banners.dart';
import 'package:babli_fashion/service_locator.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

abstract class BannersDisplayState {}

class BannersLoading extends BannersDisplayState {}

class BannersLoaded extends BannersDisplayState {
  final List<BannerEntity> banners;
  BannersLoaded({required this.banners});
}

/// Banners are a bonus on the home screen: a failure just shows none.
class BannersLoadFailure extends BannersDisplayState {}

class BannersDisplayCubit extends Cubit<BannersDisplayState> {
  BannersDisplayCubit() : super(BannersLoading());

  Future<void> displayBanners() async {
    var result = await sl<GetBannersUseCase>().call();
    if (isClosed) return;
    result.fold(
      (error) => emit(BannersLoadFailure()),
      (banners) => emit(BannersLoaded(banners: banners)),
    );
  }
}
