/// Who a product is for, stored as `gender` on every product document.
///
/// 1 and 2 keep the meaning they always had (existing products and the
/// shopper app); 3 to 6 were added for stores that sell children's wear and
/// uniforms. firestore.rules (validProduct) accepts exactly these codes.
///
/// Not the shopper's profile gender chosen at signup: that is a separate
/// field (`Users/{uid}.gender`, still 1 = Men or 2 = Women).
class ProductGender {
  static const men = 1;
  static const women = 2;
  static const unisex = 3;
  static const boys = 4;
  static const girls = 5;
  static const kids = 6;

  /// Every code, in the order the admin screens offer them.
  static const values = [men, women, unisex, boys, girls, kids];

  static bool isValid(int code) => values.contains(code);

  /// "Men", "Women", "Unisex", "Boys", "Girls", "Kids"; "No gender" for any
  /// other code.
  static String label(int code) {
    switch (code) {
      case men:
        return 'Men';
      case women:
        return 'Women';
      case unisex:
        return 'Unisex';
      case boys:
        return 'Boys';
      case girls:
        return 'Girls';
      case kids:
        return 'Kids';
      default:
        return 'No gender';
    }
  }

  /// "Men, Women, Unisex, Boys, Girls or Kids", for messages.
  static String get choices {
    var labels = [for (var code in values) label(code)];
    return '${labels.sublist(0, labels.length - 1).join(', ')} or ${labels.last}';
  }
}
