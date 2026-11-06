import 'package:flutter/foundation.dart';

/// Change counters for the catalog. The admin Products and Categories
/// sections stay alive side by side in the shell (and the product editor can
/// be opened from other sections), so each one bumps a counter after a
/// successful write and the other sections refresh the next time they are
/// shown, instead of re-reading Firestore on every visit.
class AdminCatalogSync {
  AdminCatalogSync._();

  static final ValueNotifier<int> products = ValueNotifier<int>(0);
  static final ValueNotifier<int> categories = ValueNotifier<int>(0);

  /// A product was created, edited, archived/restored or deleted.
  static void productsChanged() => products.value++;

  /// A category was created, edited or deleted.
  static void categoriesChanged() => categories.value++;
}
