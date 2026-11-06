import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:dartz/dartz.dart';
import 'package:flutter/foundation.dart';
import 'package:babli_fashion/core/firestore/firestore_paths.dart';
import 'package:babli_fashion/domain/banner/entity/banner.dart';
import 'package:babli_fashion/domain/banner/repository/banner.dart';

import '../models/banner_model.dart';

/// Reads the home screen banners. The collection is small, so every banner
/// is read and filtered here (no composite index needed).
class BannerRepositoryImpl extends BannerRepository {
  final FirebaseFirestore ? _firestore;
  final FirestorePaths _paths;

  BannerRepositoryImpl({FirebaseFirestore ? firestore, FirestorePaths ? paths})
    : _firestore = firestore,
      _paths = paths ?? const FirestorePaths.fromEnvironment();

  FirebaseFirestore get _db => _firestore ?? FirebaseFirestore.instance;

  @override
  Future<Either<String, List<BannerEntity>>> getActiveBanners() async {
    try {
      var snapshot = await _db.collection(_paths.banners).get().timeout(const Duration(seconds: 20));
      var banners = snapshot.docs
        .map((doc) => BannerModel.fromMap(doc.id, doc.data()))
        .where(BannerModel.isShowable)
        .toList()
        ..sort(BannerEntity.compare);
      return Right(banners);
    } catch (error) {
      debugPrint('Banners could not be loaded: $error');
      return const Left('Banners could not be loaded.');
    }
  }
}
