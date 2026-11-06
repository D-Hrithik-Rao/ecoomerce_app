import 'package:cloud_firestore/cloud_firestore.dart';

/// Where the business's AMC stands on a given day. Reminders only: the app
/// never locks anything because of it (MULTI_BUSINESS_SPEC.md §1 R4).
enum AmcState { none, ok, expiring, expired }

/// One billing period (`Businesses/{bid}/AmcPeriods/{periodId}`).
class AmcPeriodEntity {
  final String periodId;
  final String startDate;
  final String endDate;
  final double amount;
  final double paidAmount;

  /// `unpaid`, `partial` or `paid`.
  final String paymentStatus;
  final String notes;

  /// Razorpay payment link pasted by the Super Admin; empty: none.
  final String paymentLinkUrl;

  const AmcPeriodEntity({
    required this.periodId,
    required this.startDate,
    required this.endDate,
    this.amount = 0,
    this.paidAmount = 0,
    this.paymentStatus = 'unpaid',
    this.notes = '',
    this.paymentLinkUrl = '',
  });

  factory AmcPeriodEntity.fromMap(String id, Map<String, dynamic> data) {
    String text(String key) => data[key] is String ? (data[key] as String).trim() : '';
    double number(String key) => data[key] is num ? (data[key] as num).toDouble() : 0;
    var link = text('paymentLinkUrl');
    return AmcPeriodEntity(
      periodId: id,
      startDate: text('startDate'),
      endDate: text('endDate'),
      amount: number('amount'),
      paidAmount: number('paidAmount'),
      paymentStatus: text('paymentStatus').isEmpty ? 'unpaid' : text('paymentStatus'),
      notes: text('notes'),
      paymentLinkUrl: link.startsWith('https://') ? link : '',
    );
  }

  double get outstanding => amount - paidAmount > 0 ? amount - paidAmount : 0;
}

/// One recorded payment (`Businesses/{bid}/AmcPayments/{paymentId}`).
class AmcPaymentEntity {
  final String paymentId;
  final String periodId;
  final double amount;
  final String mode;
  final String reference;
  final DateTime ? receivedAt;
  final String receiptNo;

  const AmcPaymentEntity({
    required this.paymentId,
    required this.periodId,
    required this.amount,
    this.mode = '',
    this.reference = '',
    this.receivedAt,
    this.receiptNo = '',
  });

  factory AmcPaymentEntity.fromMap(String id, Map<String, dynamic> data) {
    String text(String key) => data[key] is String ? (data[key] as String).trim() : '';
    var received = data['receivedAt'];
    return AmcPaymentEntity(
      paymentId: id,
      periodId: text('periodId'),
      amount: data['amount'] is num ? (data['amount'] as num).toDouble() : 0,
      mode: text('mode'),
      reference: text('reference'),
      receivedAt: received is Timestamp ? received.toDate() : null,
      receiptNo: text('receiptNo'),
    );
  }

  /// "Bank transfer", "UPI", ...
  String get modeLabel {
    switch (mode) {
      case 'bank':
        return 'Bank transfer';
      case 'upi':
        return 'UPI';
      case 'cash':
        return 'Cash';
      case 'cheque':
        return 'Cheque';
      case 'razorpay_link':
        return 'Payment link';
      default:
        return mode.isEmpty ? '—' : mode;
    }
  }
}

/// The business's AMC as its admins see it: the `amc` summary of
/// `Businesses/{bid}`, the periods and the payments (newest first).
class AmcOverview {
  /// Days before the end date when the banner starts showing.
  static const expiringWindowDays = 30;

  final String currentPeriodId;
  final String endDate;
  final String paymentStatus;
  final List<AmcPeriodEntity> periods;
  final List<AmcPaymentEntity> payments;

  const AmcOverview({
    this.currentPeriodId = '',
    this.endDate = '',
    this.paymentStatus = '',
    this.periods = const [],
    this.payments = const [],
  });

  static const empty = AmcOverview();

  /// The summary's current period, or the period with the latest end date.
  AmcPeriodEntity ? get currentPeriod {
    for (var period in periods) {
      if (period.periodId == currentPeriodId) return period;
    }
    if (periods.isEmpty) return null;
    var sorted = [...periods]..sort((a, b) => b.endDate.compareTo(a.endDate));
    return sorted.first;
  }

  /// The end date that drives the reminders: the summary's, else the
  /// current period's.
  String get effectiveEndDate => endDate.isNotEmpty ? endDate : (currentPeriod?.endDate ?? '');

  String get effectivePaymentStatus => paymentStatus.isNotEmpty ? paymentStatus : (currentPeriod?.paymentStatus ?? '');

  AmcState stateOn(DateTime today) => stateFor(effectiveEndDate, today);

  int ? daysLeftOn(DateTime today) => daysLeft(effectiveEndDate, today);

  /// Payments of [periodId].
  List<AmcPaymentEntity> paymentsOf(String periodId) => payments.where((p) => p.periodId == periodId).toList();

  // ------------------------------------------------------------ Date logic

  static final _isoDate = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$');

  /// `YYYY-MM-DD` as a date, or null when invalid.
  static DateTime ? parseDate(String value) {
    var match = _isoDate.firstMatch(value.trim());
    if (match == null) return null;
    var year = int.parse(match.group(1)!);
    var month = int.parse(match.group(2)!);
    var day = int.parse(match.group(3)!);
    var date = DateTime(year, month, day);
    if (date.year != year || date.month != month || date.day != day) return null;
    return date;
  }

  /// Calendar days from [today] to [endDate]: 0 on the end date, negative
  /// after it; null without a valid end date.
  static int ? daysLeft(String endDate, DateTime today) {
    var end = parseDate(endDate);
    if (end == null) return null;
    var a = DateTime.utc(end.year, end.month, end.day);
    var b = DateTime.utc(today.year, today.month, today.day);
    return a.difference(b).inDays;
  }

  /// The AMC is valid through its end date; it is "expiring" within
  /// [expiringWindowDays] of it.
  static AmcState stateFor(String endDate, DateTime today) {
    var left = daysLeft(endDate, today);
    if (left == null) return AmcState.none;
    if (left < 0) return AmcState.expired;
    if (left <= expiringWindowDays) return AmcState.expiring;
    return AmcState.ok;
  }
}
