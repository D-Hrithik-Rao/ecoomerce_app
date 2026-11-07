/// Pure AMC date and payment logic (no clock, no Firestore): the caller
/// passes "today". Dates are `YYYY-MM-DD` strings, as stored.
class AmcLogic {
  AmcLogic._();

  /// Days before the end date when an AMC counts as "expiring", when
  /// `PlatformSettings/defaults` can not be read (see [reminderWindowDays]).
  static const expiringWindowDays = 30;

  /// The longest AMC period accepted: a typo such as 2072 for 2027 would
  /// otherwise become the "current" period for decades.
  static const maxPeriodYears = 3;

  /// The expiring window set by the Super Admin: the largest of the
  /// "reminder days before expiry" (0 when none, i.e. only the end date).
  static int reminderWindowDays(List<int> reminderDaysBefore) =>
    reminderDaysBefore.isEmpty ? 0 : reminderDaysBefore.reduce((a, b) => a > b ? a : b);

  /// True when [today] is a reminder day for an AMC ending [endDate]: one of
  /// the [reminderDaysBefore] offsets, or after expiry every
  /// [repeatAfterDays] days (1, 1 + n, 1 + 2n, ... days after the end date).
  static bool reminderDueToday(String ? endDate, DateTime today, {
    required List<int> reminderDaysBefore,
    required int repeatAfterDays,
  }) {
    var left = daysLeft(endDate, today);
    if (left == null) return false;
    if (left >= 0) return reminderDaysBefore.contains(left);
    var after = -left - 1;
    return repeatAfterDays > 0 && after % repeatAfterDays == 0;
  }

  /// Why a period can not be saved, or null: valid dates, the end not
  /// before the start, at most [maxPeriodYears] long, amount not negative.
  static String ? periodError(String startDate, String endDate, num amount) {
    var start = parseDate(startDate);
    var end = parseDate(endDate);
    if (start == null || end == null) return 'Enter valid start and end dates.';
    if (end.isBefore(start)) return 'The end date must not be before the start date.';
    if (!end.isBefore(DateTime(start.year + maxPeriodYears, start.month, start.day))) {
      return 'A period can last at most $maxPeriodYears years. Check the end date.';
    }
    if (amount < 0) return 'The amount must not be negative.';
    return null;
  }

  /// True when the inclusive date ranges [aStart]–[aEnd] and [bStart]–[bEnd]
  /// share at least one day (`YYYY-MM-DD` strings compare as dates).
  static bool overlaps(String aStart, String aEnd, String bStart, String bEnd) =>
    aStart.compareTo(bEnd) <= 0 && bStart.compareTo(aEnd) <= 0;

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

  /// The period the admin pays next (`amc.currentPeriodId`): the one with
  /// the latest end date, so a renewal's payment link shows as soon as it is
  /// created. Ties keep the later start date. Null for no periods. The
  /// reminders use [coveredUntil], not this period's end date.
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

  /// The date the AMC is valid through, which drives every reminder: the
  /// latest end date among the PAID periods and the first period (by start
  /// date, paid or not, so a new business is reminded before its first
  /// period ends). An unpaid or part-paid renewal therefore does not move
  /// the reminders a year ahead; they keep running against the period it
  /// follows until the renewal is paid. Null for no periods.
  static String ? coveredUntil<T>(Iterable<T> periods, {
    required String Function(T) endDate,
    required String Function(T) startDate,
    required bool Function(T) isPaid,
  }) {
    T ? first;
    for (var period in periods) {
      if (first == null || startDate(period).compareTo(startDate(first)) < 0) first = period;
    }
    if (first == null) return null;
    var latest = endDate(first);
    for (var period in periods) {
      if (isPaid(period) && endDate(period).compareTo(latest) > 0) latest = endDate(period);
    }
    return latest;
  }

  /// The `amc` map stored on `Businesses/{bid}`. [currentPeriodId] /
  /// [paymentStatus] name the latest period (what the admin pays next),
  /// [endDate] is the date the AMC is valid through ([coveredUntil]) and
  /// [windowDays] the Super Admin's "expiring" window, mirrored for the
  /// admin app (it can not read `PlatformSettings/defaults`).
  static Map<String, dynamic> summary({
    required String currentPeriodId,
    required String endDate,
    required String paymentStatus,
    required DateTime today,
    int windowDays = expiringWindowDays,
  }) {
    return {
      'currentPeriodId': currentPeriodId,
      'endDate': endDate,
      'paymentStatus': paymentStatus,
      'state': currentPeriodId.isEmpty ? 'none' : state(endDate, today, windowDays: windowDays),
      'windowDays': windowDays,
    };
  }

  /// [summary] for a business with these periods (the empty summary when
  /// there are none).
  static Map<String, dynamic> summaryOf<T>(Iterable<T> periods, {
    required String Function(T) id,
    required String Function(T) endDate,
    required String Function(T) startDate,
    required String Function(T) paymentStatus,
    required DateTime today,
    int windowDays = expiringWindowDays,
  }) {
    var current = currentPeriod<T>(periods, endDate: endDate, startDate: startDate);
    if (current == null) return {...emptySummary, 'windowDays': windowDays};
    return summary(
      currentPeriodId: id(current),
      endDate: coveredUntil<T>(periods, endDate: endDate, startDate: startDate, isPaid: (p) => paymentStatus(p) == 'paid')!,
      paymentStatus: paymentStatus(current),
      today: today,
      windowDays: windowDays,
    );
  }

  static const emptySummary = {
    'currentPeriodId': '',
    'endDate': '',
    'paymentStatus': '',
    'state': 'none',
  };
}
