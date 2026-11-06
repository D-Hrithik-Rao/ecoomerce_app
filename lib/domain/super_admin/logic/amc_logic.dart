/// Pure AMC date and payment logic (no clock, no Firestore): the caller
/// passes "today". Dates are `YYYY-MM-DD` strings, as stored.
class AmcLogic {
  AmcLogic._();

  /// Days before the end date when an AMC counts as "expiring".
  static const expiringWindowDays = 30;

  static final _isoDate = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$');

  /// Parses `YYYY-MM-DD` to a local midnight date, or null when invalid.
  static DateTime ? parseDate(String ? value) {
    if (value == null) return null;
    var match = _isoDate.firstMatch(value.trim());
    if (match == null) return null;
    var year = int.parse(match.group(1)!);
    var month = int.parse(match.group(2)!);
    var day = int.parse(match.group(3)!);
    var date = DateTime(year, month, day);
    // Reject 2026-02-31 and similar (DateTime would roll it over).
    if (date.year != year || date.month != month || date.day != day) return null;
    return date;
  }

  /// `YYYY-MM-DD` of the calendar date of [date].
  static String formatDate(DateTime date) {
    String two(int v) => v.toString().padLeft(2, '0');
    return '${date.year.toString().padLeft(4, '0')}-${two(date.month)}-${two(date.day)}';
  }

  /// Whole days from [today] to [endDate] (0 on the end date, negative after
  /// it), or null when [endDate] is not a valid date.
  static int ? daysLeft(String ? endDate, DateTime today) {
    var end = parseDate(endDate);
    if (end == null) return null;
    // Calendar-day difference, safe across daylight-saving changes.
    var a = DateTime.utc(end.year, end.month, end.day);
    var b = DateTime.utc(today.year, today.month, today.day);
    return a.difference(b).inDays;
  }

  /// `none` without an end date; `expired` after the end date (the AMC is
  /// valid through its end date); `expiring` within [windowDays] of it;
  /// otherwise `ok`.
  static String state(String ? endDate, DateTime today, {int windowDays = expiringWindowDays}) {
    var left = daysLeft(endDate, today);
    if (left == null) return 'none';
    if (left < 0) return 'expired';
    if (left <= windowDays) return 'expiring';
    return 'ok';
  }

  /// `paid` when [paid] covers [amount], `partial` when something was paid,
  /// otherwise `unpaid`.
  static String paymentStatus(num amount, num paid) {
    if (paid >= amount) return 'paid';
    if (paid > 0) return 'partial';
    return 'unpaid';
  }

  /// Pre-filled renewal after a period ending [previousEnd]: it starts the
  /// next day and lasts one year (ending the day before the anniversary).
  static ({String startDate, String endDate}) renewal(String previousEnd) {
    var end = parseDate(previousEnd);
    if (end == null) throw ArgumentError.value(previousEnd, 'previousEnd', 'is not a YYYY-MM-DD date');
    var start = DateTime(end.year, end.month, end.day + 1);
    return (startDate: formatDate(start), endDate: formatDate(oneYearFrom(start)));
  }

  /// End date of a one-year period starting on [start] (inclusive): the day
  /// before the same date next year (29 Feb starts end on 28 Feb).
  static DateTime oneYearFrom(DateTime start) {
    var next = DateTime(start.year + 1, start.month, start.day);
    if (next.month != start.month) next = DateTime(start.year + 1, start.month + 1, 1);
    return DateTime(next.year, next.month, next.day - 1);
  }

  /// The period that drives the business's `amc` summary: the one with the
  /// latest end date (a renewal, once created, replaces the period it
  /// follows). Ties keep the later start date. Null for no periods.
  static T ? currentPeriod<T>(Iterable<T> periods, {required String Function(T) endDate, required String Function(T) startDate}) {
    T ? best;
    for (var period in periods) {
      if (best == null) {
        best = period;
        continue;
      }
      var byEnd = endDate(period).compareTo(endDate(best));
      if (byEnd > 0 || (byEnd == 0 && startDate(period).compareTo(startDate(best)) > 0)) {
        best = period;
      }
    }
    return best;
  }

  /// The `amc` map stored on `Businesses/{bid}`.
  static Map<String, dynamic> summary({
    required String currentPeriodId,
    required String endDate,
    required String paymentStatus,
    required DateTime today,
  }) {
    return {
      'currentPeriodId': currentPeriodId,
      'endDate': endDate,
      'paymentStatus': paymentStatus,
      'state': currentPeriodId.isEmpty ? 'none' : state(endDate, today),
    };
  }

  static const emptySummary = {
    'currentPeriodId': '',
    'endDate': '',
    'paymentStatus': '',
    'state': 'none',
  };
}
