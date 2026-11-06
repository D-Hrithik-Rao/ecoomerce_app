/// Display formatting for rupee amounts. Presentation only: the values
/// themselves (and every calculation) are unchanged.
class PriceFormat {

  /// "₹1,299", "₹1,23,456" (Indian grouping) or "₹1,299.50" when there are paise.
  static String rupees(num value) {
    if (!value.isFinite) return '₹$value';
    var negative = value < 0;
    var cents = (value.abs() * 100).round();
    var whole = cents ~/ 100;
    var paise = cents % 100;
    var text = _group(whole.toString());
    if (paise != 0) text = '$text.${paise.toString().padLeft(2, '0')}';
    return '${negative ? '-' : ''}₹$text';
  }

  /// Percentage saved by [discountedPrice] on [price], or null when there is
  /// no discount (the app stores 0 for "no discount").
  static int ? discountPercent(num price, num discountedPrice) {
    if (discountedPrice <= 0 || price <= 0 || discountedPrice >= price) return null;
    var percent = ((price - discountedPrice) / price * 100).round();
    return percent < 1 ? null : percent;
  }

  static String _group(String digits) {
    if (digits.length <= 3) return digits;
    var last3 = digits.substring(digits.length - 3);
    var rest = digits.substring(0, digits.length - 3);
    var groups = <String>[];
    while (rest.length > 2) {
      groups.insert(0, rest.substring(rest.length - 2));
      rest = rest.substring(0, rest.length - 2);
    }
    if (rest.isNotEmpty) groups.insert(0, rest);
    return '${groups.join(',')},$last3';
  }
}
