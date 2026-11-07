import 'package:babli_fashion/common/bloc/branding/branding_cubit.dart';
import 'package:babli_fashion/core/configs/theme/app_palette.dart';
import 'package:babli_fashion/core/configs/theme/app_theme.dart';
import 'package:babli_fashion/data/business/repository/branding_repository_impl.dart';
import 'package:babli_fashion/data/business/source/branding_cache.dart';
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

  group('fallbacks per build', () {
    test("only the Babli build falls back to Babli's name and logo", () {
      expect(BrandingEntity.defaultBusinessNameFor('babli'), 'Babli Fashions');
      expect(BrandingEntity.defaultBusinessNameFor('acme'), 'This store');
      expect(BrandingEntity.defaultBusinessNameFor('acme', appName: 'Acme Wear'), 'Acme Wear');
      // This test build is Babli's.
      expect(BrandingEntity.defaultBusinessName, BrandingEntity.defaultBusinessNameFor('babli'));
      expect(BrandingEntity.hasBundledLogo, isTrue);
    });

    test('the footer normalises a leading © the same way as the Super Admin preview', () {
      String footer(String copyright) =>
        BrandingEntity.composeFooter(copyrightText: copyright, poweredByText: '', platformName: 'ShopKit');
      expect(footer('©2026 ShopKit'), '© 2026 ShopKit · Powered by ShopKit');
      expect(footer('© 2026 ShopKit'), '© 2026 ShopKit · Powered by ShopKit');
      expect(footer('2026 ShopKit'), '© 2026 ShopKit · Powered by ShopKit');
      expect(footer('Copyright © 2026 ShopKit'), 'Copyright © 2026 ShopKit · Powered by ShopKit');
      expect(footer('©'), 'Powered by ShopKit');
      expect(footer(''), 'Powered by ShopKit');
    });
  });

  group('BrandingRepositoryImpl', () {
    test('an unreadable document uses the copy last read on this device', () async {
      var cache = _MemoryBrandingCache();
      var db = FakeFirebaseFirestore();
      await db.doc('Businesses/babli/Public/profile').set({'name': 'Asha Sarees', 'logoUrl': 'https://cdn.test/a.png',
        'updatedAt': DateTime(2026, 11, 1)});
      var online = BrandingRepositoryImpl(firestore: db, cache: cache);
      expect((await online.getBranding()).businessName, 'Asha Sarees');
      expect(cache.documents['profile']!.containsKey('updatedAt'), isFalse, reason: 'only plain values are kept');

      var offline = BrandingRepositoryImpl(firestore: FakeFirebaseFirestore(securityRules: _denyAll), cache: cache);
      var branding = await offline.getBranding();
      expect(branding.businessName, 'Asha Sarees');
      expect(branding.businessLogoUrl, 'https://cdn.test/a.png');
      expect((await offline.getCachedBranding())!.businessName, 'Asha Sarees');
      // Nothing read: the cache is kept as it was.
      expect(cache.documents['profile']!['name'], 'Asha Sarees');
    });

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

    test('starts from the copy last read on this device when the fresh read fails', () async {
      var cubit = BrandingCubit(repository: _ThrowingBrandingRepository(cached: const BrandingEntity(businessName: 'Asha Sarees')));
      await cubit.load();
      expect(cubit.state.businessName, 'Asha Sarees');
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

class _MemoryBrandingCache implements BrandingDocumentCache {
  Map<String, Map<String, dynamic>> documents = {};

  @override
  Future<Map<String, Map<String, dynamic>>> read() async => documents;

  @override
  Future<void> write(Map<String, Map<String, dynamic>> next) async {
    // Like the real cache: only plain values survive.
    documents = {
      for (var e in next.entries)
        e.key: {for (var f in e.value.entries) if (f.value == null || f.value is String || f.value is num || f.value is bool) f.key: f.value},
    };
  }
}

const _denyAll = '''
rules_version = '2';
service cloud.firestore {
  match /databases/{database}/documents {
    match /{document=**} {
      allow read, write: if false;
    }
  }
}
''';

class _ThrowingBrandingRepository extends BrandingRepository {
  final BrandingEntity ? cached;
  _ThrowingBrandingRepository({this.cached});

  @override
  Future<BrandingEntity ?> getCachedBranding() async => cached;

  @override
  Future<BrandingEntity> getBranding() async => throw StateError('offline');
  @override
  Future<String ?> getLockReason() async => null;
  @override
  Future<bool> isStoreClosedForEveryone() async => false;
}
