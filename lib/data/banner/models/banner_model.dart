import 'package:babli_fashion/domain/banner/entity/banner.dart';

/// `Banners/{bannerId}` document. Reading is tolerant: a field of the wrong
/// type counts as missing, so one edited document can never break the home
/// screen.
class BannerModel {

  static const fieldBannerId = 'bannerId';
  static const fieldTitle = 'title';
  static const fieldSubtitle = 'subtitle';
  static const fieldButtonText = 'buttonText';
  static const fieldImage = 'image';
  static const fieldCategoryId = 'categoryId';
  static const fieldActive = 'active';
  static const fieldOrder = 'order';
  static const fieldCreatedAt = 'createdAt';

  static BannerEntity fromMap(String id, Map<String, dynamic> map) {
    String text(String key) => map[key] is String ? (map[key] as String).trim() : '';
    var order = map[fieldOrder];
    return BannerEntity(
      bannerId: id,
      title: text(fieldTitle),
      subtitle: text(fieldSubtitle),
      buttonText: text(fieldButtonText),
      image: text(fieldImage),
      categoryId: text(fieldCategoryId),
      active: map[fieldActive] == true,
      order: order is num && order.isFinite ? order.toInt() : 0,
    );
  }

  static Map<String, dynamic> toMap(BannerEntity banner) {
    return {
      fieldBannerId: banner.bannerId,
      fieldTitle: banner.title,
      fieldSubtitle: banner.subtitle,
      fieldButtonText: banner.buttonText,
      fieldImage: banner.image,
      fieldCategoryId: banner.categoryId,
      fieldActive: banner.active,
      fieldOrder: banner.order,
    };
  }

  /// Banners customers can see: active and with an https image.
  static bool isShowable(BannerEntity banner) {
    return banner.active && banner.image.toLowerCase().startsWith('https://');
  }
}
