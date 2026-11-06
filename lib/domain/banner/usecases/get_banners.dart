import 'package:dartz/dartz.dart';
import 'package:babli_fashion/core/usecase/usecase.dart';
import 'package:babli_fashion/domain/banner/entity/banner.dart';
import 'package:babli_fashion/domain/banner/repository/banner.dart';
import 'package:babli_fashion/service_locator.dart';

class GetBannersUseCase implements UseCase<Either<String, List<BannerEntity>>, dynamic> {

  @override
  Future<Either<String, List<BannerEntity>>> call({dynamic params}) {
    return sl<BannerRepository>().getActiveBanners();
  }
}
