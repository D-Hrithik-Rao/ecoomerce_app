/// Document id helpers for admin reads and writes.
class AdminIds {

  /// True for a usable Firestore document id: not blank, no '/', and not
  /// '.' or '..'. Guards every path built from an id passed in by the UI.
  static bool isValid(String ? id) {
    if (id == null || id.trim().isEmpty) return false;
    return !id.contains('/') && id != '.' && id != '..';
  }

  /// Category id derived from its title: lower-case a-z, 0-9 and '-', e.g.
  /// "Summer Sale!" -> "summer-sale". Titles without any latin letter or digit
  /// use [fallback].
  static String slug(String title, {String fallback = 'category', int maxLength = 60}) {
    var slug = title
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
      .replaceAll(RegExp(r'^-+|-+$'), '');
    if (slug.length > maxLength) {
      slug = slug.substring(0, maxLength).replaceAll(RegExp(r'-+$'), '');
    }
    return slug.isEmpty ? fallback : slug;
  }
}
