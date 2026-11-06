/// Where admin photo uploads go.
///
/// When both Cloudinary values are set, product and category photos are
/// uploaded to Cloudinary (free plan, no card needed) instead of Firebase
/// Storage, which needs the Blaze plan. Leave them empty to use Firebase
/// Storage.
///
/// Neither value is a secret: the cloud name is part of every image link, and
/// an *unsigned* upload preset is meant to be used from apps. Restrict the
/// preset in Cloudinary (folder, formats, size) because anyone who has the
/// app could upload with it.
///
/// They can also be passed at build time, e.g.
/// `flutter run --dart-define=CLOUDINARY_CLOUD_NAME=... --dart-define=CLOUDINARY_UPLOAD_PRESET=...`.
class ImageHostingConfig {
  static const cloudinaryCloudName = String.fromEnvironment('CLOUDINARY_CLOUD_NAME', defaultValue: 'dykgbqii8');
  static const cloudinaryUploadPreset = String.fromEnvironment('CLOUDINARY_UPLOAD_PRESET', defaultValue: 'babli_upload');
}
