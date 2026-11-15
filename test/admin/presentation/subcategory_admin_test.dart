import 'package:babli_fashion/domain/admin/entities/product_draft.dart';
import 'package:babli_fashion/domain/admin/repository/admin_repositories.dart';
import 'package:babli_fashion/domain/category/entity/category.dart';
import 'package:babli_fashion/presentation/admin/categories/pages/admin_category_editor.dart';
import 'package:babli_fashion/presentation/admin/products/pages/admin_product_editor.dart';
import 'package:babli_fashion/service_locator.dart';
import 'package:dartz/dartz.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_repositories.dart';
import '../../support/page_host.dart';
import '../../support/sample_data.dart';
import '../../support/test_app.dart';

const _tallPhone = Size(360, 2600);

final _polo = CategoryEntity(categoryId: 'polo', title: 'Polo', image: '', parentId: 'men');
final _jeans = CategoryEntity(categoryId: 'jeans', title: 'Jeans', image: '', parentId: 'men');

/// "Men" has the subcategories Polo and Jeans; saved categories are recorded.
class _Repository extends FakeAdminProductRepository {
  final List<CategoryDraft> savedCategories = [];

  @override
  Future<Either<String, List<CategoryEntity>>> getCategories() async =>
    Right([...SampleData.categories, _polo, _jeans]);

  @override
  Future<Either<String, CategoryEntity>> saveCategory(CategoryDraft draft) async {
    savedCategories.add(draft);
    return Right(CategoryEntity(categoryId: 'new', title: draft.title, image: '', parentId: draft.parentId));
  }
}

void main() {
  setUpScreenTests();

  late _Repository repository;

  setUp(() async {
    await setUpFakeDependencies(admin: true);
    repository = _Repository();
    sl.registerSingleton<AdminProductRepository>(repository);
  });

  Future<void> choose(WidgetTester tester, Finder dropdown, String option) async {
    await tester.ensureVisible(dropdown);
    await tester.tap(dropdown);
    await settle(tester);
    await tester.tap(find.text(option).last);
    await settle(tester);
  }

  testWidgets('the product editor offers the category\'s subcategories and saves the chosen one', (tester) async {
    // "Classic T-Shirt" is in Men.
    await pumpPushedPage(tester, () => AdminProductEditorPage(product: SampleData.products.first), size: _tallPhone);
    await settle(tester);

    var subcategory = find.byKey(const Key('product-subcategory'));
    expect(subcategory, findsOneWidget);
    await choose(tester, subcategory, 'Polo');

    var save = find.text('Save changes').last;
    await tester.ensureVisible(save);
    await tester.tap(save);
    await settle(tester);
    expect(repository.savedDrafts.single.categoryId, 'men');
    expect(repository.savedDrafts.single.subcategoryId, 'polo');
    expect(tester.takeException(), isNull);
  });

  testWidgets('a category without subcategories shows no Subcategory field', (tester) async {
    // "Summer Dress" is in Women.
    await pumpPushedPage(tester, () => AdminProductEditorPage(product: SampleData.products[2]), size: _tallPhone);
    await settle(tester);
    expect(find.byKey(const Key('product-subcategory')), findsNothing);
  });

  testWidgets('"Add subcategory" opens the category editor with the parent chosen, and saves it', (tester) async {
    await pumpPushedPage(
      tester,
      () => AdminCategoryEditorPage(categories: [...SampleData.categories, _polo, _jeans], parentId: 'men'),
      size: _tallPhone,
    );
    await settle(tester);
    expect(find.text('Men'), findsOneWidget);

    await tester.enterText(find.widgetWithText(TextField, 'Category name'), 'Shorts');
    await settle(tester);
    var save = find.textContaining('Create').last;
    await tester.ensureVisible(save);
    await tester.tap(save);
    await settle(tester);
    expect(repository.savedCategories.single.title, 'Shorts');
    expect(repository.savedCategories.single.parentId, 'men');
  });

  testWidgets('a category with subcategories stays top-level', (tester) async {
    await pumpPushedPage(
      tester,
      () => AdminCategoryEditorPage(
        category: SampleData.categories.first,
        categories: [...SampleData.categories, _polo, _jeans],
      ),
      size: _tallPhone,
    );
    await settle(tester);
    expect(find.text('This category has subcategories, so it stays a top-level category.'), findsOneWidget);
    var dropdown = tester.widget<DropdownButton<String>>(find.byType(DropdownButton<String>));
    expect(dropdown.onChanged, isNull);
  });
}
