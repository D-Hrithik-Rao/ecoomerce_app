import 'package:babli_fashion/presentation/admin/helpers/admin_format.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('currency', () {
    test('uses Indian digit grouping', () {
      expect(AdminFormat.currency(0), '₹0.00');
      expect(AdminFormat.currency(99), '₹99.00');
      expect(AdminFormat.currency(999), '₹999.00');
      expect(AdminFormat.currency(1000), '₹1,000.00');
      expect(AdminFormat.currency(12345.5), '₹12,345.50');
      expect(AdminFormat.currency(100000), '₹1,00,000.00');
      expect(AdminFormat.currency(1234567.89), '₹12,34,567.89');
      expect(AdminFormat.currency(10000000), '₹1,00,00,000.00');
      expect(AdminFormat.currency(123456789), '₹12,34,56,789.00');
    });

    test('rounds to paise and keeps the sign in front', () {
      expect(AdminFormat.currency(1499.999), '₹1,500.00');
      expect(AdminFormat.currency(0.5), '₹0.50');
      expect(AdminFormat.currency(-1500), '-₹1,500.00');
      expect(AdminFormat.currency(-250000.25), '-₹2,50,000.25');
    });
  });

  group('dates', () {
    test('date', () {
      expect(AdminFormat.date(DateTime(2026, 10, 20)), '20 Oct 2026');
      expect(AdminFormat.date(DateTime(2026, 1, 5, 23, 59)), '5 Jan 2026');
      expect(AdminFormat.date(DateTime(2025, 12, 31)), '31 Dec 2025');
      expect(AdminFormat.date(null), '—');
    });

    test('dateTime uses a 12-hour clock', () {
      expect(AdminFormat.dateTime(DateTime(2026, 10, 20, 14, 5)), '20 Oct 2026, 2:05 PM');
      expect(AdminFormat.dateTime(DateTime(2026, 10, 20, 0, 0)), '20 Oct 2026, 12:00 AM');
      expect(AdminFormat.dateTime(DateTime(2026, 10, 20, 12, 30)), '20 Oct 2026, 12:30 PM');
      expect(AdminFormat.dateTime(DateTime(2026, 10, 20, 9, 7)), '20 Oct 2026, 9:07 AM');
      expect(AdminFormat.dateTime(DateTime(2026, 10, 20, 23, 59)), '20 Oct 2026, 11:59 PM');
      expect(AdminFormat.dateTime(null), '—');
    });

    test('UTC values are shown in local time', () {
      var utc = DateTime.utc(2026, 10, 20, 12);
      expect(AdminFormat.dateTime(utc), AdminFormat.dateTime(utc.toLocal()));
    });
  });

  test('plural', () {
    expect(AdminFormat.plural(0, 'item'), '0 items');
    expect(AdminFormat.plural(1, 'item'), '1 item');
    expect(AdminFormat.plural(3, 'item'), '3 items');
    expect(AdminFormat.plural(1, 'category', 'categories'), '1 category');
    expect(AdminFormat.plural(2, 'category', 'categories'), '2 categories');
  });
}
