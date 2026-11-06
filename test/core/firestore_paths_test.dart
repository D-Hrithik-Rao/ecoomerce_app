import 'package:babli_fashion/core/firestore/firestore_paths.dart';
import 'package:babli_fashion/core/tenant/business_context.dart';
import 'package:babli_fashion/data/admin/helpers/admin_storage.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const paths = FirestorePaths(BusinessContext(businessId: 'babli'));

  group('legacy store paths (unchanged until the business switch)', () {
    test('catalog collections and documents stay at the root', () {
      expect(paths.products, 'Products');
      expect(paths.product('p1'), 'Products/p1');
      expect(paths.categories, 'Categories');
      expect(paths.category('men'), 'Categories/men');
      expect(paths.banners, 'Banners');
      expect(paths.banner('b1'), 'Banners/b1');
      expect(paths.ages, 'Ages');
    });

    test('users and their cart, favorites and orders', () {
      expect(paths.users, 'Users');
      expect(paths.user('u1'), 'Users/u1');
      expect(paths.cart('u1'), 'Users/u1/Cart');
      expect(paths.cartItem('u1', 'c1'), 'Users/u1/Cart/c1');
      expect(paths.favorites('u1'), 'Users/u1/Favorites');
      expect(paths.userOrders('u1'), 'Users/u1/Orders');
      expect(paths.userOrder('u1', 'o1'), 'Users/u1/Orders/o1');
      expect(paths.orderPathOf('u1', 'o1'), 'Users/u1/Orders/o1');
    });

    test('collection group, audits and the admin audit log', () {
      expect(paths.ordersGroup, 'Orders');
      expect(paths.orderAudits, 'OrderAudits');
      expect(paths.orderAudit('o1'), 'OrderAudits/o1');
      expect(paths.adminAuditLog, 'AdminAuditLog');
    });

    test('image folders and the Cloudinary prefix', () {
      expect(paths.productImagesFolder('p1'), 'Products/Images/p1/');
      expect(paths.categoryImagesFolder, 'Categories/Images/');
      expect(paths.bannerImagesFolder, 'Banners/Images/');
      expect(paths.cloudinaryRoot, 'babli');
      expect(paths.cloudinaryFolder('Products/Images/p1/'), 'babli/Products/Images/p1');
      expect(paths.cloudinaryFolder('Banners/Images/'), 'babli/Banners/Images');
    });

    test('AdminStorage keeps the same legacy folders', () {
      expect(AdminStorage.productImagesFolder, 'Products/Images');
      expect(AdminStorage.productImagePrefix('p1'), paths.productImagesFolder('p1'));
      expect(AdminStorage.categoryImagePrefix, paths.categoryImagesFolder);
      expect(AdminStorage.bannerImagePrefix, paths.bannerImagesFolder);
    });

    test('another business id does not change the legacy paths yet', () {
      const other = FirestorePaths(BusinessContext(businessId: 'acme', tenantId: 'acme-x1'));
      expect(other.products, 'Products');
      expect(other.cart('u1'), 'Users/u1/Cart');
      expect(other.cloudinaryRoot, 'babli');
    });
  });

  group('business-scoped paths (spec §3.2, not used yet)', () {
    const acme = FirestorePaths(BusinessContext(businessId: 'acme'));

    test('business documents', () {
      expect(acme.businessDoc, 'Businesses/acme');
      expect(acme.publicProfile, 'Businesses/acme/Public/profile');
      expect(acme.storeSettings, 'Businesses/acme/Settings/store');
      expect(acme.businessStats, 'Businesses/acme/Stats/summary');
    });

    test('business collections', () {
      expect(acme.businessUser('u1'), 'Businesses/acme/Users/u1');
      expect(acme.businessCart('u1'), 'Businesses/acme/Users/u1/Cart');
      expect(acme.businessFavorites('u1'), 'Businesses/acme/Users/u1/Favorites');
      expect(acme.businessProducts, 'Businesses/acme/Products');
      expect(acme.businessCategories, 'Businesses/acme/Categories');
      expect(acme.businessBanners, 'Businesses/acme/Banners');
      expect(acme.businessOrder('o1'), 'Businesses/acme/Orders/o1');
      expect(acme.businessOrderAudits, 'Businesses/acme/OrderAudits');
      expect(acme.admin('u1'), 'Businesses/acme/Admins/u1');
      expect(acme.adminKey('abc'), 'Businesses/acme/AdminKeys/abc');
      expect(acme.amcPeriod('2026'), 'Businesses/acme/AmcPeriods/2026');
      expect(acme.amcPayment('pay1'), 'Businesses/acme/AmcPayments/pay1');
      expect(acme.amcPaymentLinks, 'Businesses/acme/AmcPaymentLinks');
      expect(acme.integration('cod'), 'Businesses/acme/Integrations/cod');
      expect(acme.businessAuditLog, 'Businesses/acme/AuditLog');
    });
  });

  test('platform paths (spec §3.1, not used yet)', () {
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
