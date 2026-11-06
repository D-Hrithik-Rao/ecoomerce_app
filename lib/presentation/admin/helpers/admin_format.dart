/// Display formatting for the admin dashboard (no intl dependency).
class AdminFormat {

  static const _months = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'
  ];

  /// Rupee amount with Indian digit grouping, e.g. ₹1,23,456.50.
  static String currency(num amount) {
    // Order totals are written by the customer app, so they can be anything.
    if (!amount.isFinite) return '—';
    var negative = amount < 0;
    var value = amount.abs();
    if (value >= 1e15) {
      return '${negative ? '-' : ''}₹${value.toStringAsExponential(2)}';
    }
    var fixed = value.toStringAsFixed(2);
    var parts = fixed.split('.');
    if (parts.length < 2) parts = [parts.first, '00'];
    var whole = parts[0];
    String grouped;
    if (whole.length <= 3) {
      grouped = whole;
    } else {
      var last3 = whole.substring(whole.length - 3);
      var rest = whole.substring(0, whole.length - 3);
      var buffer = StringBuffer();
      for (var i = 0; i < rest.length; i++) {
        if (i > 0 && (rest.length - i) % 2 == 0) buffer.write(',');
        buffer.write(rest[i]);
      }
      grouped = '$buffer,$last3';
    }
    return '${negative ? '-' : ''}₹$grouped.${parts[1]}';
  }

  /// e.g. 20 Oct 2026. Returns an em dash for null.
  static String date(DateTime ? value) {
    if (value == null) return '—';
    var local = value.toLocal();
    return '${local.day} ${_months[local.month - 1]} ${local.year}';
  }

  /// e.g. 20 Oct 2026, 2:05 PM. Returns an em dash for null.
  static String dateTime(DateTime ? value) {
    if (value == null) return '—';
    var local = value.toLocal();
    var hour = local.hour % 12 == 0 ? 12 : local.hour % 12;
    var minute = local.minute.toString().padLeft(2, '0');
    var period = local.hour < 12 ? 'AM' : 'PM';
    return '${date(local)}, $hour:$minute $period';
  }

  /// "1 item" / "3 items".
  static String plural(int count, String singular, [String ? pluralForm]) {
    return '$count ${count == 1 ? singular : (pluralForm ?? '${singular}s')}';
  }
}
