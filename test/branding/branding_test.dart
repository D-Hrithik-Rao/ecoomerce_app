import 'package:babli_fashion/common/bloc/branding/branding_cubit.dart';
import 'package:babli_fashion/core/configs/theme/app_palette.dart';
import 'package:babli_fashion/core/configs/theme/app_theme.dart';
import 'package:babli_fashion/data/business/repository/branding_repository_impl.dart';
import 'package:babli_fashion/domain/business/entities/branding.dart';
import 'package:babli_fashion/domain/business/repository/business_repositories.dart';
import 'package:babli_fashion/presentation/settings/pages/settings.dart';
import 'package:babli_fashion/service_locator.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_repositories.dart';
import '../support/test_app.dart';

void main() {
  group('BrandingEntity', () {
    test('defaults are the bundled store and the placeholder platform texts', () {
      const branding = BrandingEntity.defaults;
      expect(branding.businessName, 'Babli Fashions');
      expect(branding.businessLogoUrl, isEmpty);
      expect(branding.platformName, 'Your Platform');
      expect(branding.footerText, '© 2026 Your Platform. All rights reserved. · Powered by Your Platform');
      expect(branding.platformSupport, 'your platform provider');
      expect(branding.closedForEveryone, isFalse);
    });

    test('documents override the defaults; the © is added once', () {
      var branding = BrandingEntity.fromDocuments(
        platform: {'platformName': 'ShopKit', 'copyrightText': '2026 ShopKit Pvt Ltd', 'supportEmail': 'help@shopkit.test',
          'logoUrl': 'http://insecure.test/logo.png'},
        profile: {'name': 'Asha Sarees', 'logoUrl': 'https://cdn.test/asha.png', 'status': 'locked', 'lockMode': 'all'},
        store: {'contactEmail': 'asha@shop.test', 'contactPhone': '+91 90000 00000'},
      );
      expect(branding.footerText, '© 2026 ShopKit Pvt Ltd · Powered by ShopKit');
      expect(branding.platformLogoUrl, isEmpty, reason: 'only https URLs are used');
      expect(branding.businessName, 'Asha Sarees');
      expect(branding.businessLogoUrl, 'https://cdn.test/asha.png');
      expect(branding.platformSupport, 'help@shopkit.test');
      expect(branding.storeContact, 'asha@shop.test, +91 90000 00000');
      expect(branding.closedForEveryone, isTrue);
    });

    test('a custom powered-by text and an empty copyright', () {
      var branding = BrandingEntity.fromDocuments(platform: {
        'platformName': 'ShopKit', 'copyrightText': '', 'poweredByText': 'Built with ShopKit'});
      expect(branding.footerText, 'Built with ShopKit');
    });
  });

  group('BrandingRepositoryImpl', () {
    test('reads the three documents', () async {
      var db = FakeFirebaseFirestore();
      await db.doc('PlatformSettings/branding').set({'platformName': 'ShopKit', 'copyrightText': '© 2026 ShopKit'});
      await db.doc('Businesses/babli/Public/profile').set({'name': 'Babli', 'status': 'active', 'lockMode': ''});
      await db.doc('Businesses/babli/Settings/store').set({'shippingFee': 49, 'contactEmail': 'hi@babli.test'});
      var repository = BrandingRepositoryImpl(firestore: db);

      var branding = await repository.getBranding();
      expect(branding.footerText, '© 2026 ShopKit · Powered by ShopKit');
      expect(branding.businessName, 'Babli');
      expect(branding.contactEmail, 'hi@babli.test');
      expect(await repository.isStoreClosedForEveryone(), isFalse);

      await db.doc('Businesses/babli/Public/profile').set({'name': 'Babli', 'status': 'locked', 'lockMode': 'all'});
      await db.doc('Businesses/babli').set({'lockReason': 'Unpaid AMC'});
      expect(await repository.isStoreClosedForEveryone(), isTrue);
      expect(await repository.getLockReason(), 'Unpaid AMC');
    });

    test('an admin-only lock does not close the store', () async {
      var db = FakeFirebaseFirestore();
      await db.doc('Businesses/babli/Public/profile').set({'name': 'Babli', 'status': 'locked', 'lockMode': 'admin'});
      expect(await BrandingRepositoryImpl(firestore: db).isStoreClosedForEveryone(), isFalse);
    });

    test('nothing readable gives the defaults', () async {
      var repository = BrandingRepositoryImpl(firestore: FakeFirebaseFirestore());
      var branding = await repository.getBranding();
      expect(branding.footerText, BrandingEntity.defaults.footerText);
      expect(branding.businessName, BrandingEntity.defaultBusinessName);
      expect(await repository.getLockReason(), isNull);
    });
  });

  group('BrandingCubit', () {
    test('loads the branding and keeps the defaults when it fails', () async {
      var cubit = BrandingCubit(repository: FakeBrandingRepository(branding: const BrandingEntity(platformName: 'ShopKit')));
      expect(cubit.state.platformName, 'Your Platform');
      await cubit.load();
      expect(cubit.state.platformName, 'ShopKit');

      var failing = BrandingCubit(repository: _ThrowingBrandingRepository());
      await failing.load();
      expect(failing.state.platformName, 'Your Platform');
    });
  });

  group('theme', () {
    test('text buttons decide by the palette brightness, not by identity', () {
      expect(AppTheme.isDarkPalette(AppPalette.dark), isTrue);
      expect(AppTheme.isDarkPalette(AppPalette.light), isFalse);
      // A copy of the dark palette (as a business color would make) is still dark.
      expect(AppTheme.isDarkPalette(AppPalette.dark.copyWith()), isTrue);
      var darkButton = AppTheme.dark.textButtonTheme.style!.foregroundColor!.resolve({});
      var lightButton = AppTheme.light.textButtonTheme.style!.foregroundColor!.resolve({});
      expect(darkButton, AppPalette.dark.textEmphasis);
      expect(lightButton, AppPalette.light.primary);
    });
  });

  group('Settings → About', () {
    setUpScreenTests();

    testWidgets('shows the copyright line and the store contact', (tester) async {
      await setUpFakeDependencies();
      (sl<BrandingRepository>() as FakeBrandingRepository).branding = const BrandingEntity(
        platformName: 'ShopKit', copyrightText: '© 2026 ShopKit', contactEmail: 'hi@babli.test');
      await pumpScreen(
        tester,
        BlocProvider(create: (context) => BrandingCubit()..load(), child: const SettingsPage()),
        mode: ThemeMode.light,
        name: 'settings/about',
      );

      expect(find.text('About'), findsOneWidget);
      expect(find.text('© 2026 ShopKit · Powered by ShopKit'), findsOneWidget);
      await tester.ensureVisible(find.text('About'));
      await tester.tap(find.text('About'));
      await settle(tester);
      expect(find.text('Babli Fashions'), findsOneWidget);
      expect(find.text('hi@babli.test'), findsOneWidget);
    });
  });
}

class _ThrowingBrandingRepository extends BrandingRepository {
  @override
  Future<BrandingEntity> getBranding() async => throw StateError('offline');
  @override
  Future<String ?> getLockReason() async => null;
  @override
  Future<bool> isStoreClosedForEveryone() async => false;
}
