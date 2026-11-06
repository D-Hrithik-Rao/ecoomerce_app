import 'package:babli_fashion/core/firestore/firestore_paths.dart';
import 'package:babli_fashion/core/tenant/business_context.dart';
import 'package:babli_fashion/data/admin/helpers/admin_storage.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const paths = FirestorePaths(BusinessContext(businessId: 'babli'));

  group('store paths under Businesses/{bid}', () {
    test('catalog collections and documents', () {
      expect(paths.products, 'Businesses/babli/Products');
      expect(paths.product('p1'), 'Businesses/babli/Products/p1');
      expect(paths.categories, 'Businesses/babli/Categories');
      expect(paths.category('men'), 'Businesses/babli/Categories/men');
      expect(paths.banners, 'Businesses/babli/Banners');
      expect(paths.banner('b1'), 'Businesses/babli/Banners/b1');
    });

    test('Ages stays global', () {
      expect(paths.ages, 'Ages');
    });

    test('users with their cart and favorites', () {
      expect(paths.users, 'Businesses/babli/Users');
      expect(paths.user('u1'), 'Businesses/babli/Users/u1');
      expect(paths.cart('u1'), 'Businesses/babli/Users/u1/Cart');
      expect(paths.cartItem('u1', 'c1'), 'Businesses/babli/Users/u1/Cart/c1');
      expect(paths.favorites('u1'), 'Businesses/babli/Users/u1/Favorites');
    });

    test('orders, order audits and the audit log', () {
      expect(paths.orders, 'Businesses/babli/Orders');
      expect(paths.order('o1'), 'Businesses/babli/Orders/o1');
      expect(paths.orderAudits, 'Businesses/babli/OrderAudits');
      expect(paths.orderAudit('o1'), 'Businesses/babli/OrderAudits/o1');
      expect(paths.auditLog, 'Businesses/babli/AuditLog');
    });

    test('Storage folders and the Cloudinary prefix', () {
      expect(paths.productImagesFolder('p1'), 'Businesses/babli/Products/Images/p1/');
      expect(paths.categoryImagesFolder, 'Businesses/babli/Categories/Images/');
      expect(paths.bannerImagesFolder, 'Businesses/babli/Banners/Images/');
      expect(paths.cloudinaryRoot, 'businesses/babli');
      expect(paths.cloudinaryFolder(paths.productImagesFolder('p1')), 'businesses/babli/Products/Images/p1');
      expect(paths.cloudinaryFolder(paths.bannerImagesFolder), 'businesses/babli/Banners/Images');
      // A folder without the business prefix goes under it too.
      expect(paths.cloudinaryFolder('Categories/Images/'), 'businesses/babli/Categories/Images');
    });

    test('AdminStorage keeps the legacy folder names', () {
      expect(AdminStorage.productImagesFolder, 'Products/Images');
      expect(AdminStorage.categoryImagePrefix, 'Categories/Images/');
      expect(AdminStorage.bannerImagePrefix, 'Banners/Images/');
    });

    test('another business id moves every store path', () {
      const other = FirestorePaths(BusinessContext(businessId: 'acme', tenantId: 'acme-x1'));
      expect(other.products, 'Businesses/acme/Products');
      expect(other.cart('u1'), 'Businesses/acme/Users/u1/Cart');
      expect(other.order('o1'), 'Businesses/acme/Orders/o1');
      expect(other.cloudinaryRoot, 'businesses/acme');
      expect(other.ages, 'Ages');
    });
  });

  group('business administration paths (spec §3.2)', () {
    const acme = FirestorePaths(BusinessContext(businessId: 'acme'));

    test('business documents', () {
      expect(acme.businessDoc, 'Businesses/acme');
      expect(acme.publicProfile, 'Businesses/acme/Public/profile');
      expect(acme.storeSettings, 'Businesses/acme/Settings/store');
      expect(acme.businessStats, 'Businesses/acme/Stats/summary');
    });

    test('business collections', () {
      expect(acme.admin('u1'), 'Businesses/acme/Admins/u1');
      expect(acme.adminKey('abc'), 'Businesses/acme/AdminKeys/abc');
      expect(acme.amcPeriod('2026'), 'Businesses/acme/AmcPeriods/2026');
      expect(acme.amcPayment('pay1'), 'Businesses/acme/AmcPayments/pay1');
      expect(acme.amcPaymentLinks, 'Businesses/acme/AmcPaymentLinks');
      expect(acme.integration('cod'), 'Businesses/acme/Integrations/cod');
    });
  });

  test('platform paths (spec §3.1)', () {
    expect(paths.platformAdmin('sa1'), 'PlatformAdmins/sa1');
    expect(paths.platformBranding, 'PlatformSettings/branding');
    expect(paths.platformDefaults, 'PlatformSettings/defaults');
    expect(paths.integrationCatalogEntry('cod'), 'IntegrationCatalog/cod');
    expect(paths.tenant('_default'), 'Tenants/_default');
    expect(paths.platformAuditLog, 'PlatformAuditLog');
    expect(paths.platformReceiptCounter('26-27'), 'PlatformCounters/receipt_26-27');
  });

  test('fromEnvironment uses the default business', () {
    expect(const FirestorePaths.fromEnvironment().businessId, 'babli');
  });
}
