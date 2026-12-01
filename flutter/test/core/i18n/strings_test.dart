import 'package:flutter_test/flutter_test.dart';
import 'package:raghif/core/i18n/strings.dart';

/// Arabic counts change shape after two: 3–10 take the plural, 11 and up take
/// the singular accusative. The store list header used to say "10 مخبز" for
/// every count, which reads as broken Arabic.
void main() {
  group('guestSummary', () {
    String summary(int stores, int bags) => Strings.guestSummary(stores, bags);
    // Digits are wrapped in a left-to-right isolate, so they are checked apart
    // from the word that follows.
    String counted(int n, String word) => '${Strings.ltr('$n')} $word';

    test('pluralises 3–10 with the plural form', () {
      expect(summary(10, 960), contains(counted(10, 'مخابز متاحة')));
      expect(summary(3, 5), contains(counted(3, 'مخابز متاحة')));
    });

    test('uses the singular accusative from 11 up', () {
      expect(summary(11, 100), contains(counted(11, 'مخبزًا متاحًا')));
      expect(summary(10, 960), contains(counted(960, 'رغيفًا متبقيًا')));
    });

    test('one and two drop the digit', () {
      expect(summary(1, 1), contains('مخبز متاح'));
      expect(summary(1, 1), contains('رغيف متبقٍ'));
      expect(summary(2, 2), contains('مخبزان متاحان'));
      expect(summary(2, 2), contains('رغيفان متبقيان'));
    });

    test('digits sit inside a left-to-right isolate', () {
      expect(summary(10, 960), contains(Strings.ltr('10')));
      expect(summary(10, 960), contains(Strings.ltr('960')));
    });
  });

  group('purchaseWindowRange', () {
    test('keeps the range in reading order under RTL', () {
      final line = Strings.purchaseWindowRange('06:00', '14:00');
      // \u2066 (LRI) ... \u2069 (PDI) around the pair; without it the dash and
      // the two clock times reorder and the window reads backwards.
      expect(line, contains('\u206606:00 – 14:00\u2069'));
      expect(line.startsWith('وقت الشراء: '), isTrue);
    });
  });
}
