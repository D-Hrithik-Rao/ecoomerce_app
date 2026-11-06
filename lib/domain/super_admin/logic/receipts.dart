/// AMC receipt numbering (MULTI_BUSINESS_SPEC.md §0.1 "Receipts").
///
/// Receipts look like `AMC/26-27/0001` and are numbered per Indian financial
/// year (1 April to 31 March) from `PlatformCounters/receipt_{fy}.next`.
class Receipts {
  Receipts._();

  /// Financial year of [date] as `yy-yy`, e.g. 6 Nov 2026 -> `26-27`,
  /// 15 Mar 2027 -> `26-27`, 1 Apr 2027 -> `27-28`.
  static String financialYear(DateTime date) {
    var startYear = date.month >= DateTime.april ? date.year : date.year - 1;
    String two(int year) => (year % 100).toString().padLeft(2, '0');
    return '${two(startYear)}-${two(startYear + 1)}';
  }

  /// Counter document id for [financialYear], e.g. `receipt_26-27`.
  static String counterId(String financialYear) => 'receipt_$financialYear';

  /// `AMC/{fy}/NNNN`; numbers above 9999 keep their digits (the rules allow
  /// 4 to 6).
  static String receiptNo(String financialYear, int sequence) {
    if (sequence < 1) throw ArgumentError.value(sequence, 'sequence', 'must be at least 1');
    return 'AMC/$financialYear/${sequence.toString().padLeft(4, '0')}';
  }

  /// What one payment does to the counter: the receipt sequence to use and
  /// the counter's new `next`. A missing counter (new financial year) gives
  /// receipt 1 and creates the counter with `next: 2`.
  static ReceiptAllocation allocate(int ? currentNext) {
    var sequence = (currentNext == null || currentNext < 1) ? 1 : currentNext;
    return ReceiptAllocation(sequence: sequence, nextAfter: sequence + 1, createsCounter: currentNext == null);
  }
}

class ReceiptAllocation {
  final int sequence;
  final int nextAfter;
  final bool createsCounter;

  const ReceiptAllocation({required this.sequence, required this.nextAfter, required this.createsCounter});
}
