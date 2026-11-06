/// Editable form of a home screen banner.
class BannerDraft {
  /// null when creating a banner.
  final String ? bannerId;
  final String title;
  final String subtitle;
  final String buttonText;
  final String image;
  final String categoryId;
  final bool active;
  final int order;

  const BannerDraft({
    required this.bannerId,
    required this.title,
    required this.subtitle,
    required this.buttonText,
    required this.image,
    required this.categoryId,
    required this.active,
    required this.order,
  });

  bool get isNew => bannerId == null;
}

/// Checks shared by the banner editor and the save use case. Limits match
/// firestore.rules (validBanner).
class BannerDraftValidator {
  static const fieldTitle = 'title';
  static const fieldSubtitle = 'subtitle';
  static const fieldButtonText = 'buttonText';
  static const fieldImage = 'image';
  static const fieldOrder = 'order';

  static const maxTitleLength = 60;
  static const maxSubtitleLength = 90;
  static const maxButtonTextLength = 24;
  static const maxOrder = 999;

  /// A message for every invalid field; empty when the draft is valid.
  static Map<String, String> validate(BannerDraft draft) {
    var errors = <String, String>{};

    var image = draft.image.trim();
    if (image.isEmpty) {
      errors[fieldImage] = 'Add a banner image.';
    } else if (!image.toLowerCase().startsWith('https://') || image.length <= 'https://'.length) {
      errors[fieldImage] = 'Use an image link that starts with https://.';
    } else if (image.length > 2048) {
      errors[fieldImage] = 'This image link is too long.';
    }

    var title = draft.title.trim();
    if (title.length > maxTitleLength) {
      errors[fieldTitle] = 'Keep the title under $maxTitleLength characters.';
    }
    if (draft.subtitle.trim().length > maxSubtitleLength) {
      errors[fieldSubtitle] = 'Keep the subtitle under $maxSubtitleLength characters.';
    } else if (title.isEmpty && draft.subtitle.trim().isNotEmpty) {
      errors[fieldSubtitle] = 'Add a title too, or clear the subtitle for an image-only banner.';
    }
    if (draft.buttonText.trim().length > maxButtonTextLength) {
      errors[fieldButtonText] = 'Keep the button text under $maxButtonTextLength characters.';
    }
    if (draft.order < 0 || draft.order > maxOrder) {
      errors[fieldOrder] = 'Use a position from 0 to $maxOrder.';
    }
    return errors;
  }
}
