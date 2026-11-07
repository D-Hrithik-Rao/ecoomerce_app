import 'package:babli_fashion/domain/business/entities/amc.dart';
import 'package:babli_fashion/domain/business/repository/business_repositories.dart';
import 'package:babli_fashion/presentation/admin/amc/amc_banner.dart';
import 'package:babli_fashion/presentation/admin/pages/admin_shell.dart';
import 'package:babli_fashion/presentation/admin/settings/pages/admin_settings.dart';
import 'package:babli_fashion/service_locator.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_repositories.dart';
import '../../support/test_app.dart';

FakeAdminSettingsRepository _settings() => sl<AdminSettingsRepository>() as FakeAdminSettingsRepository;

AmcOverview _amc({required String endDate, String status = 'unpaid', String link = ''}) => AmcOverview(
  currentPeriodId: 'p1',
  endDate: endDate,
  paymentStatus: status,
  periods: [
    AmcPeriodEntity(periodId: 'p1', startDate: '2025-12-01', endDate: endDate, amount: 12000,
      paidAmount: status == 'paid' ? 12000 : 0, paymentStatus: status, paymentLinkUrl: link),
  ],
);

void main() {
  final today = DateTime(2026, 11, 6);

  group('AmcBanner.reminderFor', () {
    test('information within 30 days, a warning after the end date, nothing otherwise', () {
      var expiring = AmcBanner.reminderFor(_amc(endDate: '2026-12-01'), today)!;
      expect(expiring.expired, isFalse);
      expect(expiring.message, 'Your AMC expires on 1 Dec 2026 (in 25 days). Renew it to keep your store supported.');

      var expired = AmcBanner.reminderFor(_amc(endDate: '2026-11-01'), today)!;
      expect(expired.expired, isTrue);
      expect(expired.message, startsWith('Your AMC expired on 1 Nov 2026'));

      expect(AmcBanner.reminderFor(_amc(endDate: '2026-11-06'), today)!.message, startsWith('Your AMC expires today'));
      expect(AmcBanner.reminderFor(_amc(endDate: '2027-06-30'), today), isNull);
      expect(AmcBanner.reminderFor(AmcOverview.empty, today), isNull);
    });

    test('AMC states by date', () {
      expect(AmcOverview.stateFor('2026-12-06', today), AmcState.expiring);
      expect(AmcOverview.stateFor('2026-12-07', today), AmcState.ok);
      expect(AmcOverview.stateFor('2026-11-05', today), AmcState.expired);
      expect(AmcOverview.stateFor('', today), AmcState.none);
      expect(AmcOverview.stateFor('2026-02-31', today), AmcState.none);
    });
  });

  group('screens', () {
    setUpScreenTests();

    testWidgets('Store: saves the shipping fee, free shipping and contacts', (tester) async {
      await setUpFakeDependencies(admin: true);
      await pumpScreen(tester, AdminSettingsPage(today: today), mode: ThemeMode.light, name: 'admin/settings_store');

      expect(find.text('Store'), findsOneWidget);
      await tester.enterText(find.byKey(const ValueKey('shipping-fee-field')), '49');
      await tester.enterText(find.byKey(const ValueKey('free-shipping-field')), '');
      await tester.tap(find.text('Save store settings'));
      await settle(tester);

      var saved = _settings().savedStore.single;
      expect(saved.shippingFee, 49);
      expect(saved.freeShippingAbove, isNull);
      expect(saved.contactEmail, 'hello@babli.test');
      expect(find.text('Store settings saved.'), findsOneWidget);
    });

    testWidgets('Store: an invalid amount is explained and nothing is saved', (tester) async {
      await setUpFakeDependencies(admin: true);
      await pumpScreen(tester, AdminSettingsPage(today: today), mode: ThemeMode.dark, name: 'admin/settings_store_error',
        interact: (tester) async {
          await tester.enterText(find.byKey(const ValueKey('shipping-fee-field')), '');
          await tester.tap(find.text('Save store settings'));
        });
      expect(find.text('Enter the shipping fee (0 for free shipping).'), findsOneWidget);
      expect(_settings().savedStore, isEmpty);
    });

    testWidgets('Payments & Shipping: COD switch and settings; coming-soon providers', (tester) async {
      await setUpFakeDependencies(admin: true);
      await pumpScreen(tester, AdminSettingsPage(today: today), mode: ThemeMode.light, name: 'admin/settings_payments',
        interact: (tester) async => tester.tap(find.text('Payments & Shipping')));

      expect(find.text('Cash on Delivery'), findsOneWidget);
      expect(find.text('Razorpay'), findsOneWidget);
      expect(find.text('Coming soon'), findsOneWidget);
      expect(tester.widget<EditableText>(find.descendant(
        of: find.byKey(const ValueKey('cod-charge-field')), matching: find.byType(EditableText))).controller.text, '20');

      await tester.tap(find.byKey(const ValueKey('cod-switch')));
      await settle(tester);
      var off = _settings().savedIntegrations.single;
      expect(off.providerId, 'cod');
      expect(off.enabled, isFalse);
      expect(off.status, 'off');
      expect(off.settings, {'extraCharge': 20.0, 'maxOrderValue': 5000.0});

      await tester.enterText(find.byKey(const ValueKey('cod-limit-field')), '');
      await tester.enterText(find.byKey(const ValueKey('cod-charge-field')), '35');
      await tester.ensureVisible(find.text('Save COD settings'));
      await tester.tap(find.text('Save COD settings'));
      await settle(tester);
      var saved = _settings().savedIntegrations.last;
      expect(saved.settings, {'extraCharge': 35.0, 'maxOrderValue': null});
      // Above the rules' limit: explained, not saved as ₹0.
      var count = _settings().savedIntegrations.length;
      await tester.enterText(find.byKey(const ValueKey('cod-charge-field')), '500000');
      await tester.tap(find.text('Save COD settings'));
      await settle(tester);
      expect(find.text('The COD charge can be at most ₹1,00,000.'), findsOneWidget);
      expect(_settings().savedIntegrations, hasLength(count));
    });

    testWidgets('AMC: current period, Pay now and the payment history', (tester) async {
      await setUpFakeDependencies(admin: true);
      _settings().amc = AmcOverview(
        currentPeriodId: 'p1',
        endDate: '2026-12-01',
        paymentStatus: 'partial',
        periods: const [
          AmcPeriodEntity(periodId: 'p1', startDate: '2025-12-02', endDate: '2026-12-01', amount: 12000,
            paidAmount: 5000, paymentStatus: 'partial', paymentLinkUrl: 'https://rzp.io/l/babli'),
        ],
        payments: [
          AmcPaymentEntity(paymentId: 'x', periodId: 'p1', amount: 5000, mode: 'bank', reference: 'NEFT-1',
            receivedAt: DateTime(2026, 10, 1), receiptNo: 'AMC/26-27/0003'),
        ],
      );
      var opened = <Uri>[];
      await pumpScreen(
        tester,
        AdminSettingsPage(today: today, openPaymentLink: (url) async {
          opened.add(url);
          return true;
        }),
        mode: ThemeMode.dark,
        name: 'admin/settings_amc',
        interact: (tester) async => tester.tap(find.text('AMC')),
      );

      expect(find.text('Expiring soon'), findsOneWidget);
      expect(find.text('1 Dec 2026 (in 25 days)'), findsOneWidget);
      expect(find.text('Partly paid'), findsOneWidget);
      expect(find.text('Receipt AMC/26-27/0003'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('amc-pay-now')));
      await settle(tester);
      expect(opened.single.toString(), 'https://rzp.io/l/babli');
    });

    testWidgets('AMC: no Pay now without a link', (tester) async {
      await setUpFakeDependencies(admin: true);
      await pumpScreen(tester, AdminSettingsPage(today: today), mode: ThemeMode.light, name: 'admin/settings_amc_paid',
        interact: (tester) async => tester.tap(find.text('AMC')));
      expect(find.text('Receipt AMC/26-27/0001'), findsOneWidget);
      expect(find.byKey(const ValueKey('amc-pay-now')), findsNothing);
    });

    // 844 x 390: a phone in landscape, where the six-destination rail must scroll.
    for (var size in const [Size(320, 640), Size(390, 844), Size(844, 390), Size(1280, 800)]) {
      testWidgets('the shell reaches Settings at ${size.width.toInt()} dp, existing tabs keep working', (tester) async {
        await setUpFakeDependencies(admin: true);
        await pumpScreen(tester, const AdminShell(), mode: ThemeMode.light, size: size,
          name: 'admin/shell_settings_${size.width.toInt()}');
        await tester.tap(find.text('Settings').last);
        await settle(tester);
        expect(find.byType(AdminSettingsPage), findsOneWidget);
        expect(find.byKey(const ValueKey('shipping-fee-field')), findsOneWidget);

        await tester.tap(find.text('Orders').last);
        await settle(tester);
        expect(find.byKey(const ValueKey('shipping-fee-field')), findsNothing);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('the shell shows the AMC banner when it expires soon, and the business name', (tester) async {
      await setUpFakeDependencies(admin: true);
      var end = DateTime.now().add(const Duration(days: 10));
      String two(int v) => v.toString().padLeft(2, '0');
      _settings().amc = _amc(endDate: '${end.year}-${two(end.month)}-${two(end.day)}');
      await pumpScreen(tester, const AdminShell(), mode: ThemeMode.dark, name: 'admin/shell_amc_banner');

      expect(find.byKey(const ValueKey('amc-banner')), findsOneWidget);
      expect(find.textContaining('Your AMC expires on'), findsOneWidget);
      expect(find.byKey(const ValueKey('admin-business-name')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('amc-banner')));
      await settle(tester);
      expect(find.byType(AdminSettingsPage), findsOneWidget);
      // Opens on the AMC sub-tab, also when Settings was already open on
      // another one.
      int section() => DefaultTabController.of(tester.element(find.byType(TabBarView))).index;
      expect(section(), 2);
      DefaultTabController.of(tester.element(find.byType(TabBarView))).animateTo(0);
      await tester.tap(find.text('Orders').last);
      await settle(tester);
      await tester.tap(find.byKey(const ValueKey('amc-banner')));
      await settle(tester);
      expect(section(), 2);
    });

    testWidgets('no banner while the AMC is fine', (tester) async {
      await setUpFakeDependencies(admin: true);
      _settings().amc = _amc(endDate: '2099-01-01', status: 'paid');
      await pumpScreen(tester, const AdminShell(), mode: ThemeMode.light, name: 'admin/shell_no_banner');
      expect(find.byKey(const ValueKey('amc-banner')), findsNothing);
    });
  });
}
