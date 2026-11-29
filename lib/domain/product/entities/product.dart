// ignore_for_file: public_member_api_docs, sort_constructors_first
import 'package:cloud_firestore/cloud_firestore.dart';
import 'color.dart';

class ProductEntity {
  final String categoryId;
  final List < ProductColorEntity > colors;
  final Timestamp createdDate;
  final num discountedPrice;
  final int gender;
  final List < String > images;
  final num price;
  final List < String > sizes;
  final String productId;
  final int salesNumber;
  final String title;

  /// Units in stock, managed by admins. `null` means stock is not tracked.
  final int ? stock;

  /// Archived products stay in Firestore but are hidden from the store.
  final bool archived;

  final String description;

  /// Stock keeping unit: the store's own product code, upper case and unique
  /// (the bulk upload key). Required when admins save a product; '' only for
  /// products created before SKUs existed.
  final String sku;

  /// Subcategory (a category whose parent is [categoryId]); '' for none.
  final String subcategoryId;

  /// Try-on image: an https link to a front photo of only the garment on a
  /// transparent background (PNG), which the "Try it on" screen places over
  /// the customer's photo. '' when the product has none (no try-on button).
  final String tryOnImage;

  ProductEntity({
    required this.categoryId,
    required this.colors,
    required this.createdDate,
    required this.discountedPrice,
    required this.gender,
    required this.images,
    required this.price,
    required this.sizes,
    required this.productId,
    required this.salesNumber,
    required this.title,
    this.stock,
    this.archived = false,
    this.description = '',
    this.sku = '',
    this.subcategoryId = '',
    this.tryOnImage = '',
  });

  bool get hasTryOn => tryOnImage.trim().isNotEmpty;
}
