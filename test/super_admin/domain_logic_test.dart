import 'dart:math';

import 'package:babli_fashion/domain/super_admin/entities/business.dart';
import 'package:babli_fashion/domain/super_admin/entities/records.dart';
import 'package:babli_fashion/domain/super_admin/logic/amc_logic.dart';
import 'package:babli_fashion/domain/super_admin/logic/business_rules.dart';
import 'package:babli_fashion/domain/super_admin/logic/dashboard_summary.dart';
import 'package:babli_fashion/domain/super_admin/logic/licence_key.dart';
import 'package:babli_fashion/domain/super_admin/logic/receipts.dart';
import 'package:babli_fashion/domain/super_admin/logic/share_links.dart';
import 'package:flutter_test/flutter_test.dart';

BusinessRecord biz(String id, {String tenant = 't', String status = 'active', String end = '', String pay = '', String period = ''}) {
  return BusinessRecord(
    id: id,
    profile: BusinessProfile(name: id.toUpperCase(), tenantId: tenant),
    status: status,
    amc: AmcSummary(currentPeriodId: period, endDate: end, paymentStatus: pay),
  );
}

void main() {
  group('LicenceKey', () {
    test('known sha256 vector (lower-case hex of the normalised key)', () {
      expect(
        LicenceKey.hashOf('BBL7-K9Q2-MXD4-TPRA'),
        '0b08e799874646e80aa038d0a7697faec46dc72bfd4b53674909edccdb217524',
      );
      expect(
        LicenceKey.hashOf('ABCDEFGHJKLMNPQR'),
        '7cf629bb82226bfb6356859edb341b8f36a74d8997c4fe385dbef6dc85c5c4bb',
      );
    });

    test('normalise removes dashes and whitespace and upper-cases', () {
      expect(LicenceKey.normalise(' bbl7-k9q2 mxd4\ttpra '), 'BBL7K9Q2MXD4TPRA');
      expect(LicenceKey.hashOf('bbl7 k9q2-mxd4-tpra'), LicenceKey.hashOf('BBL7K9Q2MXD4TPRA'));
      expect(LicenceKey.format('bbl7k9q2mxd4tpra'), 'BBL7-K9Q2-MXD4-TPRA');
    });

    test('generated keys: 16 characters of the alphabet in groups of 4', () {
      var random = Random(42);
      var seen = <String>{};
      for (var i = 0; i < 200; i++) {
        var key = LicenceKey.generate(random);
        expect(key.formatted, matches(RegExp(r'^[ABCDEFGHJKLMNPQRSTUVWXYZ23456789]{4}(-[ABCDEFGHJKLMNPQRSTUVWXYZ23456789]{4}){3}$')));
        expect(key.normalised.length, 16);
        expect(LicenceKey.isWellFormed(key.formatted), isTrue);
        expect(key.last4, key.normalised.substring(12));
        expect(key.hash, matches(RegExp(r'^[0-9a-f]{64}$')));
        expect(key.hash, LicenceKey.hashOf(key.formatted));
        seen.add(key.normalised);
      }
      expect(seen.length, 200);
      expect(LicenceKey.alphabet.contains('0'), isFalse);
      expect(LicenceKey.alphabet.contains('O'), isFalse);
      expect(LicenceKey.alphabet.contains('1'), isFalse);
      expect(LicenceKey.alphabet.contains('I'), isFalse);
      expect(LicenceKey.alphabet.length, 32);
    });

    test('secure generation works without a seed and toString hides the key', () {
      var key = LicenceKey.generate();
      expect(LicenceKey.isWellFormed(key.formatted), isTrue);
      expect(key.toString(), isNot(contains(key.normalised.substring(0, 8))));
      expect(LicenceKey.isWellFormed('BBL7-K9Q2-MXD4-TPR0'), isFalse);
      expect(LicenceKey.isWellFormed('BBL7-K9Q2-MXD4'), isFalse);
    });
  });

  group('Receipts', () {
    test('Indian financial year runs April to March', () {
      expect(Receipts.financialYear(DateTime(2026, 11, 6)), '26-27');
      expect(Receipts.financialYear(DateTime(2027, 3, 31, 23, 59)), '26-27');
      expect(Receipts.financialYear(DateTime(2027, 4, 1)), '27-28');
      expect(Receipts.financialYear(DateTime(2026, 1, 15)), '25-26');
      expect(Receipts.financialYear(DateTime(2099, 6, 1)), '99-00');
      expect(Receipts.financialYear(DateTime(2009, 5, 1)), '09-10');
    });

    test('receipt numbers', () {
      expect(Receipts.receiptNo('26-27', 1), 'AMC/26-27/0001');
      expect(Receipts.receiptNo('26-27', 42), 'AMC/26-27/0042');
      expect(Receipts.receiptNo('26-27', 12345), 'AMC/26-27/12345');
      expect(() => Receipts.receiptNo('26-27', 0), throwsArgumentError);
      expect(Receipts.counterId('26-27'), 'receipt_26-27');
    });

    test('allocation: a new year creates the counter at 2 and uses 1', () {
      var fresh = Receipts.allocate(null);
      expect(fresh.sequence, 1);
      expect(fresh.nextAfter, 2);
      expect(fresh.createsCounter, isTrue);
      var later = Receipts.allocate(7);
      expect(later.sequence, 7);
      expect(later.nextAfter, 8);
      expect(later.createsCounter, isFalse);
    });
  });

  group('AmcLogic', () {
    var today = DateTime(2026, 11, 6, 15, 30);

    test('state boundaries (valid through the end date; 30-day window)', () {
      expect(AmcLogic.state('', today), 'none');
      expect(AmcLogic.state('not-a-date', today), 'none');
      expect(AmcLogic.state('2026-11-05', today), 'expired');
      expect(AmcLogic.state('2026-11-06', today), 'expiring');
      expect(AmcLogic.state('2026-12-06', today), 'expiring');
      expect(AmcLogic.state('2026-12-07', today), 'ok');
      expect(AmcLogic.state('2027-11-05', today), 'ok');
    });

    test('daysLeft and date parsing', () {
      expect(AmcLogic.daysLeft('2026-11-06', today), 0);
      expect(AmcLogic.daysLeft('2026-11-16', today), 10);
      expect(AmcLogic.daysLeft('2026-10-31', today), -6);
      expect(AmcLogic.parseDate('2026-02-31'), isNull);
      expect(AmcLogic.parseDate('2028-02-29'), DateTime(2028, 2, 29));
      expect(AmcLogic.formatDate(DateTime(2026, 4, 1)), '2026-04-01');
    });

    test('payment status', () {
      expect(AmcLogic.paymentStatus(10000, 0), 'unpaid');
      expect(AmcLogic.paymentStatus(10000, 2500), 'partial');
      expect(AmcLogic.paymentStatus(10000, 10000), 'paid');
      expect(AmcLogic.paymentStatus(10000, 12000), 'paid');
      expect(AmcLogic.paymentStatus(0, 0), 'paid');
    });

    test('renewal pre-fills the next year', () {
      var r = AmcLogic.renewal('2026-11-30');
      expect(r.startDate, '2026-12-01');
      expect(r.endDate, '2027-11-30');
      var yearEnd = AmcLogic.renewal('2026-12-31');
      expect(yearEnd.startDate, '2027-01-01');
      expect(yearEnd.endDate, '2027-12-31');
      var leap = AmcLogic.renewal('2028-02-28');
      expect(leap.startDate, '2028-02-29');
      expect(leap.endDate, '2029-02-28');
      expect(() => AmcLogic.renewal('bad'), throwsArgumentError);
      expect(AmcLogic.oneYearFrom(DateTime(2026, 4, 1)), DateTime(2027, 3, 31));
    });

    test('current period is the one with the latest end date', () {
      var periods = const [
        AmcPeriod(id: 'a', startDate: '2025-11-01', endDate: '2026-10-31', amount: 1),
        AmcPeriod(id: 'c', startDate: '2027-11-01', endDate: '2028-10-31', amount: 1),
        AmcPeriod(id: 'b', startDate: '2026-11-01', endDate: '2027-10-31', amount: 1),
      ];
      var current = AmcLogic.currentPeriod<AmcPeriod>(periods, endDate: (p) => p.endDate, startDate: (p) => p.startDate);
      expect(current!.id, 'c');
      expect(AmcLogic.currentPeriod<AmcPeriod>(const [], endDate: (p) => p.endDate, startDate: (p) => p.startDate), isNull);
    });

    test('summary map', () {
      expect(
        AmcLogic.summary(currentPeriodId: 'p1', endDate: '2026-11-20', paymentStatus: 'unpaid', today: today),
        {'currentPeriodId': 'p1', 'endDate': '2026-11-20', 'paymentStatus': 'unpaid', 'state': 'expiring', 'windowDays': 30},
      );
      expect(AmcLogic.emptySummary['state'], 'none');
    });
  });

  group('DashboardSummary', () {
    test('counts and AMC lists computed from the businesses list', () {
      var today = DateTime(2026, 11, 6);
      var list = [
        biz('a', end: '2027-06-01', pay: 'paid', period: 'p'),
        biz('b', status: 'locked', end: '2026-10-01', pay: 'unpaid', period: 'p'),
        biz('c', end: '2026-11-20', pay: 'partial', period: 'p'),
        biz('d'),
      ];
      var s = DashboardSummary.compute(list, today);
      expect(s.total, 4);
      expect(s.active, 3);
      expect(s.locked, 1);
      expect(s.expiring.map((b) => b.id), ['c']);
      expect(s.expired.map((b) => b.id), ['b']);
      expect(s.unpaid.map((b) => b.id), ['b', 'c']);
      expect(DashboardSummary.matchesAmcFilter(list[3], AmcFilter.none, today), isTrue);
      expect(DashboardSummary.matchesAmcFilter(list[0], AmcFilter.ok, today), isTrue);
      expect(DashboardSummary.matchesAmcFilter(list[1], AmcFilter.unpaid, today), isTrue);
      expect(DashboardSummary.matchesSearch(list[2], 'C'), isTrue);
      expect(DashboardSummary.matchesSearch(list[2], 'zzz'), isFalse);
    });
  });

  group('BusinessRules', () {
    test('business id slug', () {
      expect(BusinessRules.businessId('acme'), isNull);
      expect(BusinessRules.businessId('ab1-shop'), isNull);
      expect(BusinessRules.businessId('ab'), isNotNull);
      expect(BusinessRules.businessId('Acme'), isNotNull);
      expect(BusinessRules.businessId('1acme'), isNotNull);
      expect(BusinessRules.businessId('a' * 31), isNotNull);
      expect(BusinessRules.businessId('new'), isNotNull);
    });

    test('field validators', () {
      expect(BusinessRules.gstin('27AAPFU0939F1ZV'), isNull);
      expect(BusinessRules.gstin('27AAPFU0939F1Z'), isNotNull);
      expect(BusinessRules.optionalHttpsUrl('http://x.com/logo.png'), isNotNull);
      expect(BusinessRules.optionalHttpsUrl('https://x.com/logo.png'), isNull);
      expect(BusinessRules.optionalColor('#E91E63'), isNull);
      expect(BusinessRules.optionalColor('red'), isNotNull);
      expect(BusinessRules.parseColor('#FF0000')!.toARGB32(), 0xFFFF0000);
      expect(BusinessRules.amount('-1'), isNotNull);
      expect(BusinessRules.amount('', allowEmpty: true), isNull);
      expect(BusinessRules.amount('0', positive: true), isNotNull);
    });

    test('tenant slot check', () {
      var others = [biz('babli', tenant: ''), biz('acme', tenant: 'acme-t1')];
      expect(BusinessRules.tenantCheck(businessId: 'shop', tenantId: 'acme-t1', others: others).error, contains('acme'));
      expect(BusinessRules.tenantCheck(businessId: 'shop', tenantId: '', others: others).error, contains('babli'));
      var fine = BusinessRules.tenantCheck(businessId: 'shop', tenantId: 'shop-t2', others: others);
      expect(fine.error, isNull);
      expect(fine.warning, isNull);
      var noPool = BusinessRules.tenantCheck(businessId: 'shop', tenantId: '', others: [biz('acme', tenant: 'x')]);
      expect(noPool.error, isNull);
      expect(noPool.warning, contains('reserved'));
      expect(BusinessRules.tenantCheck(businessId: 'babli', tenantId: '', others: others).error, isNull);
    });
  });

  group('ShareLinks and branding', () {
    test('mailto and WhatsApp links are encoded', () {
      var mail = ShareLinks.email(to: 'a@b.com', subject: 'Hi there', body: 'Line 1\nKey: AB&C');
      expect(mail.toString(), startsWith('mailto:a@b.com?subject=Hi%20there&body='));
      expect(mail.toString(), contains('AB%26C'));
      expect(ShareLinks.whatsApp(phone: '98765 43210', text: 'x y').toString(), 'https://wa.me/919876543210?text=x%20y');
      expect(ShareLinks.whatsApp(text: 'k').toString(), 'https://wa.me/?text=k');
    });

    test('reminder text mentions the end date, amount and link', () {
      var b = biz('acme');
      var period = const AmcPeriod(id: 'p', startDate: '2025-12-01', endDate: '2026-11-30', amount: 12000, paidAmount: 2000,
        paymentLinkUrl: 'https://rzp.io/l/abc');
      var msg = ShareLinks.amcReminder(business: b, period: period, today: DateTime(2026, 11, 6), branding: const PlatformBranding());
      expect(msg.body, contains('30 Nov 2026'));
      expect(msg.body, contains('Rs. 10000'));
      expect(msg.body, contains('https://rzp.io/l/abc'));
    });

    test('footer does not double the copyright sign', () {
      expect(const PlatformBranding().footer, '© 2026 Your Platform. All rights reserved. · Powered by Your Platform');
      expect(const PlatformBranding(platformName: 'Shopify', copyrightText: 'Acme 2026').footer, '© Acme 2026 · Powered by Shopify');
    });
  });
}
