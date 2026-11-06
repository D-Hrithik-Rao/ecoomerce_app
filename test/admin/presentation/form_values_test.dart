import 'package:babli_fashion/presentation/admin/products/helpers/form_values.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('normalizeImageUrl', () {
    test('lower-cases a capitalised scheme and keeps the rest as typed', () {
      // The store only loads links that start with a lower-case "http".
      expect(normalizeImageUrl('Https://cdn.example.com/Tee.JPG'), 'https://cdn.example.com/Tee.JPG');
      expect(normalizeImageUrl('  HTTPS://cdn.example.com/a.jpg?x=Y '), 'https://cdn.example.com/a.jpg?x=Y');
      expect(normalizeImageUrl('HTTP://example.com/b.png'), 'http://example.com/b.png');
    });

    test('leaves a lower-case link unchanged apart from trimming', () {
      expect(normalizeImageUrl('https://example.com/c.webp'), 'https://example.com/c.webp');
      expect(normalizeImageUrl(' https://example.com/c.webp\n'), 'https://example.com/c.webp');
    });

    test('accepts what validateImageUrl accepts', () {
      for (var url in ['Https://cdn.example.com/tee.jpg', 'HTTPS://cdn.example.com/tee.jpg']) {
        expect(validateImageUrl(url), isNull);
        expect(validateImageUrl(normalizeImageUrl(url)), isNull);
        expect(normalizeImageUrl(url), startsWith('https://'));
      }
    });
  });
}
