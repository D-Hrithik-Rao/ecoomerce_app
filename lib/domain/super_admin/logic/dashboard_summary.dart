import '../entities/business.dart';
import '../entities/records.dart';
import 'amc_logic.dart';

/// AMC filter values for the businesses list.
enum AmcFilter { all, ok, expiring, expired, none, unpaid }

/// Dashboard numbers computed on the device from the businesses list (Spark
/// mode has no stats documents). AMC states are recomputed from each
/// business's `amc.endDate` and [today], so they are current even when the
/// stored `amc.state` is older. The reminder settings of
/// `PlatformSettings/defaults` decide the expiring window and the
/// "reminder due today" businesses (reminders are sent by hand on Spark).
class DashboardSummary {
  final int total;
  final int active;
  final int locked;
  final List<BusinessRecord> expiring;
  final List<BusinessRecord> expired;
  final List<BusinessRecord> unpaid;

  /// Businesses whose AMC reaches one of the reminder offsets today, or is
  /// expired and due for the repeated reminder.
  final List<BusinessRecord> reminderDue;

  /// Days before the end date that count as "expiring".
  final int windowDays;

  const DashboardSummary({
    required this.total,
    required this.active,
    required this.locked,
    required this.expiring,
    required this.expired,
    required this.unpaid,
    this.reminderDue = const [],
    this.windowDays = AmcLogic.expiringWindowDays,
  });

  factory DashboardSummary.compute(
    Iterable<BusinessRecord> businesses,
    DateTime today, {
    PlatformDefaults defaults = const PlatformDefaults(),
  }) {
    var list = businesses.toList();
    var window = AmcLogic.reminderWindowDays(defaults.reminderDaysBefore);
    var expiring = <BusinessRecord>[];
    var expired = <BusinessRecord>[];
    var due = <BusinessRecord>[];
    for (var b in list) {
      var state = amcStateOf(b, today, windowDays: window);
      switch (state) {
        case 'expiring':
          expiring.add(b);
          break;
        case 'expired':
          expired.add(b);
          break;
      }
      if (state != 'none' && AmcLogic.reminderDueToday(b.amc.endDate, today,
          reminderDaysBefore: defaults.reminderDaysBefore, repeatAfterDays: defaults.reminderRepeatAfterDays)) {
        due.add(b);
      }
    }
    int byEnd(BusinessRecord a, BusinessRecord b) => a.amc.endDate.compareTo(b.amc.endDate);
    expiring.sort(byEnd);
    expired.sort(byEnd);
    return DashboardSummary(
      total: list.length,
      active: list.where((b) => !b.isLocked).length,
      locked: list.where((b) => b.isLocked).length,
      expiring: expiring,
      expired: expired,
      unpaid: list.where((b) => b.amc.currentPeriodId.isNotEmpty && b.amc.isUnpaid).toList()..sort(byEnd),
      reminderDue: due..sort(byEnd),
      windowDays: window,
    );
  }

  /// The AMC state of [business] today, "expiring" within [windowDays].
  static String amcStateOf(BusinessRecord business, DateTime today, {int windowDays = AmcLogic.expiringWindowDays}) {
    if (business.amc.currentPeriodId.isEmpty && business.amc.endDate.isEmpty) return 'none';
    return AmcLogic.state(business.amc.endDate, today, windowDays: windowDays);
  }

  static bool matchesAmcFilter(BusinessRecord business, AmcFilter filter, DateTime today,
      {int windowDays = AmcLogic.expiringWindowDays}) {
    switch (filter) {
      case AmcFilter.all:
        return true;
      case AmcFilter.unpaid:
        return business.amc.currentPeriodId.isNotEmpty && business.amc.isUnpaid;
      case AmcFilter.ok:
      case AmcFilter.expiring:
      case AmcFilter.expired:
      case AmcFilter.none:
        return amcStateOf(business, today, windowDays: windowDays) == filter.name;
    }
  }

  /// Case-insensitive match on id, name, legal name, contact or GSTIN.
  static bool matchesSearch(BusinessRecord business, String query) {
    var q = query.trim().toLowerCase();
    if (q.isEmpty) return true;
    var p = business.profile;
    return [business.id, p.name, p.legalName, p.gstin, p.contact.name, p.contact.email, p.contact.phone, p.address.city]
      .any((field) => field.toLowerCase().contains(q));
  }
}
