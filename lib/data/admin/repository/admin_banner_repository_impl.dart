import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:dartz/dartz.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/foundation.dart';
import 'package:babli_fashion/core/firestore/firestore_paths.dart';
import 'package:babli_fashion/data/banner/models/banner_model.dart';
import 'package:babli_fashion/domain/admin/entities/banner_draft.dart';
import 'package:babli_fashion/domain/admin/repository/admin_repositories.dart';
import 'package:babli_fashion/domain/banner/entity/banner.dart';

import '../helpers/admin_errors.dart';
import '../helpers/admin_ids.dart';
import '../source/admin_firebase.dart';
import '../source/admin_image_uploader.dart';
import '../source/cloudinary_uploader.dart';

/// Home screen banners in the `Banners` collection and their images.
class AdminBannerRepositoryImpl extends AdminBannerRepository {
  static const _bannerMissing = 'This banner no longer exists. Refresh and try again.';

  final AdminFirebase _firebase;
  final CloudinaryUploader _imageHost;

  AdminBannerRepositoryImpl({
    FirebaseFirestore ? firestore,
    FirebaseAuth ? auth,
    FirebaseStorage ? storage,
    CloudinaryUploader imageHost = const CloudinaryUploader.fromConfig(),
    FirestorePaths ? paths,
  }) : _firebase = AdminFirebase(firestore: firestore, auth: auth, storage: storage, paths: paths),
       _imageHost = imageHost;

  @override
  Future<Either<String, List<BannerEntity>>> getBanners() {
    return guardAdmin(() async {
      var snapshot = await _firebase.banners.get();
      return snapshot.docs
        .map((doc) => BannerModel.fromMap(doc.id, doc.data()))
        .toList()
        ..sort(BannerEntity.compare);
    });
  }

  @override
  Future<Either<String, BannerEntity>> saveBanner(BannerDraft draft) async {
    // The rules refuse invalid banners with a bare permission error, so
    // validate here too.
    var errors = BannerDraftValidator.validate(draft);
    if (errors.isNotEmpty) return Left(errors.values.first);
    var bannerId = draft.bannerId;
    if (!draft.isNew && !AdminIds.isValid(bannerId)) return const Left(_bannerMissing);

    return guardAdmin(() async {
      var ref = bannerId == null ? _firebase.banners.doc() : _firebase.banners.doc(bannerId);
      var banner = BannerEntity(
        bannerId: ref.id,
        title: draft.title.trim(),
        subtitle: draft.subtitle.trim(),
        buttonText: draft.buttonText.trim(),
        image: draft.image.trim(),
        categoryId: draft.categoryId.trim(),
        active: draft.active,
        order: draft.order,
      );
      var data = {...BannerModel.toMap(banner), ..._firebase.adminStamp()};
      if (draft.isNew) {
        await ref.set({...data, BannerModel.fieldCreatedAt: FieldValue.serverTimestamp()});
      } else {
        await ref.update(data);
      }
      return banner;
    });
  }

  @override
  Future<Either<String, BannerEntity>> setBannerActive(BannerEntity banner, bool active) async {
    if (!AdminIds.isValid(banner.bannerId)) return const Left(_bannerMissing);
    return guardAdmin(() async {
      await _firebase.banners.doc(banner.bannerId).update({
        BannerModel.fieldActive: active,
        ..._firebase.adminStamp(),
      });
      return BannerEntity(
        bannerId: banner.bannerId,
        title: banner.title,
        subtitle: banner.subtitle,
        buttonText: banner.buttonText,
        image: banner.image,
        categoryId: banner.categoryId,
        active: active,
        order: banner.order,
      );
    });
  }

  @override
  Future<Either<String, String>> deleteBanner(BannerEntity banner) async {
    if (!AdminIds.isValid(banner.bannerId)) return const Left(_bannerMissing);
    return guardAdmin(() async {
      var ref = _firebase.banners.doc(banner.bannerId);
      var snapshot = await ref.get();
      await ref.delete();
      var name = banner.title.trim().isEmpty ? 'The banner' : '"${banner.title.trim()}"';
      return snapshot.exists ? '$name was deleted.' : '$name was already deleted.';
    });
  }

  @override
  Future<Either<String, String>> uploadBannerImage({
    required Uint8List bytes,
    required String fileName,
  }) {
    return AdminImageUploader(_firebase, _imageHost).upload(
      folder: _firebase.paths.bannerImagesFolder,
      bytes: bytes,
      fileName: fileName,
    );
  }
}
