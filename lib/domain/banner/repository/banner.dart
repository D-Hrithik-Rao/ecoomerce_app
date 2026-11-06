import 'package:dartz/dartz.dart';

import '../entity/banner.dart';

abstract class BannerRepository {

  /// Active banners with an image, in display order. Left = user-facing message.
  Future<Either<String, List<BannerEntity>>> getActiveBanners();
}
