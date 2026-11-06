import '../entities/business.dart';
import 'amc_logic.dart';

/// AMC filter values for the businesses list.
enum AmcFilter { all, ok, expiring, expired, none, unpaid }

/// Dashboard numbers computed on the device from the businesses list (Spark
/// mode has no stats documents). AMC states are recomputed from each
/// business's `amc.endDate` and [today], so they are current even when the
/// stored `amc.state` is older.
class DashboardSummary {
  final int total;
  final int active;
  final int locked;
  final List<BusinessRecord> expiring;
  final List<BusinessRecord> expired;
  final List<BusinessRecord> unpaid;

  const DashboardSummary({
    required this.total,
    required this.active,
    required this.locked,
    required this.expiring,
    required this.expired,
    required this.unpaid,
  });

  factory DashboardSummary.compute(Iterable<BusinessRecord> businesses, DateTime today) {
    var list = businesses.toList();
    var expiring = <BusinessRecord>[];
    var expired = <BusinessRecord>[];
    for (var b in list) {
      switch (amcStateOf(b, today)) {
        case 'expiring':
          expiring.add(b);
          break;
        case 'expired':
          expired.add(b);
          break;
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
    );
  }

  /// The AMC state of [business] today.
  static String amcStateOf(BusinessRecord business, DateTime today) {
    if (business.amc.currentPeriodId.isEmpty && business.amc.endDate.isEmpty) return 'none';
    return AmcLogic.state(business.amc.endDate, today);
  }

  static bool matchesAmcFilter(BusinessRecord business, AmcFilter filter, DateTime today) {
    switch (filter) {
      case AmcFilter.all:
        return true;
      case AmcFilter.unpaid:
        return business.amc.currentPeriodId.isNotEmpty && business.amc.isUnpaid;
      case AmcFilter.ok:
      case AmcFilter.expiring:
      case AmcFilter.expired:
      case AmcFilter.none:
        return amcStateOf(business, today) == filter.name;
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
