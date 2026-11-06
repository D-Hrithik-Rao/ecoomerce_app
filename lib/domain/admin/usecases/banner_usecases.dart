import 'dart:typed_data';

import 'package:dartz/dartz.dart';
import 'package:babli_fashion/core/usecase/usecase.dart';
import 'package:babli_fashion/domain/banner/entity/banner.dart';
import 'package:babli_fashion/service_locator.dart';

import '../entities/banner_draft.dart';
import '../repository/admin_repositories.dart';

// Admin management of the home screen banners.

class GetAdminBannersUseCase implements UseCase<Either<String, List<BannerEntity>>, dynamic> {
  @override
  Future<Either<String, List<BannerEntity>>> call({dynamic params}) {
    return sl<AdminBannerRepository>().getBanners();
  }
}

class SaveBannerUseCase implements UseCase<Either<String, BannerEntity>, BannerDraft> {
  @override
  Future<Either<String, BannerEntity>> call({BannerDraft ? params}) async {
    var errors = BannerDraftValidator.validate(params!);
    if (errors.isNotEmpty) return Left(errors.values.first);
    return sl<AdminBannerRepository>().saveBanner(params);
  }
}

class SetBannerActiveParams {
  final BannerEntity banner;
  final bool active;
  const SetBannerActiveParams({required this.banner, required this.active});
}

class SetBannerActiveUseCase implements UseCase<Either<String, BannerEntity>, SetBannerActiveParams> {
  @override
  Future<Either<String, BannerEntity>> call({SetBannerActiveParams ? params}) {
    return sl<AdminBannerRepository>().setBannerActive(params!.banner, params.active);
  }
}

class DeleteBannerUseCase implements UseCase<Either<String, String>, BannerEntity> {
  @override
  Future<Either<String, String>> call({BannerEntity ? params}) {
    return sl<AdminBannerRepository>().deleteBanner(params!);
  }
}

class UploadBannerImageParams {
  final Uint8List bytes;
  final String fileName;
  const UploadBannerImageParams({required this.bytes, required this.fileName});
}

class UploadBannerImageUseCase implements UseCase<Either<String, String>, UploadBannerImageParams> {
  /// Matches the 5 MB limit of the other admin image uploads.
  static const maxBytes = 5 * 1024 * 1024;

  @override
  Future<Either<String, String>> call({UploadBannerImageParams ? params}) async {
    if (params!.bytes.lengthInBytes > maxBytes) {
      return const Left('Images must be smaller than 5 MB.');
    }
    return sl<AdminBannerRepository>().uploadBannerImage(bytes: params.bytes, fileName: params.fileName);
  }
}
