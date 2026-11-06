/// A promotional banner on the store's home screen, managed by admins
/// (`Banners` collection).
class BannerEntity {
  final String bannerId;

  /// Headline shown on the banner. Empty for an image-only banner (the
  /// artwork already contains its text).
  final String title;
  final String subtitle;

  /// Label of the button, e.g. "Shop Now". Empty = no button.
  final String buttonText;

  /// https image URL.
  final String image;

  /// Category the banner opens; empty = the banner does not open anything.
  final String categoryId;

  /// Only active banners are shown to customers.
  final bool active;

  /// Position among the banners, lowest first.
  final int order;

  const BannerEntity({
    required this.bannerId,
    required this.title,
    required this.subtitle,
    required this.buttonText,
    required this.image,
    required this.categoryId,
    required this.active,
    required this.order,
  });

  bool get hasText => title.trim().isNotEmpty;

  bool get opensCategory => categoryId.trim().isNotEmpty;

  /// Lowest [order] first, then by title.
  static int compare(BannerEntity a, BannerEntity b) {
    var byOrder = a.order.compareTo(b.order);
    if (byOrder != 0) return byOrder;
    var byTitle = a.title.toLowerCase().compareTo(b.title.toLowerCase());
    return byTitle != 0 ? byTitle : a.bannerId.compareTo(b.bannerId);
  }
}
