import 'package:flutter_test/flutter_test.dart';
import 'package:sycore_guard/sycore_guard.dart';

void main() {
  const verifier = QuoteVerifier();

  test('grounds a quote and computes offsets from the text', () {
    const text = 'اسمي مريم وعندي سكري';
    final result = verifier.verify(text, const [
      RawQuote(quote: 'مريم', category: 'PERSON_NAME', confidence: 0.9),
    ]);

    expect(result.verified, hasLength(1));
    final quote = result.verified.single;
    expect(quote.start, 5);
    expect(quote.end, 9);
    expect(text.substring(quote.start, quote.end), 'مريم');
    expect(result.dropped, 0);
    expect(result.isUntrustworthy, isFalse);
  });

  test('drops an ungrounded quote and reports the ratio', () {
    const text = 'اسمي مريم';
    final result = verifier.verify(text, const [
      RawQuote(quote: 'مريم', category: 'PERSON_NAME'),
      RawQuote(quote: 'Ahmed', category: 'PERSON_NAME'),
    ]);

    expect(result.verified, hasLength(1));
    expect(result.dropped, 1);
    expect(result.total, 2);
    expect(result.isUntrustworthy, isTrue);
  });

  test('a single ungrounded quote out of many stays under the threshold', () {
    const text = 'مريم وأحمد وخالد وسعيد';
    final result = verifier.verify(text, const [
      RawQuote(quote: 'مريم', category: 'PERSON_NAME'),
      RawQuote(quote: 'أحمد', category: 'PERSON_NAME'),
      RawQuote(quote: 'خالد', category: 'PERSON_NAME'),
      RawQuote(quote: 'سعيد', category: 'PERSON_NAME'),
      RawQuote(quote: 'Ahmed', category: 'PERSON_NAME'),
    ]);

    expect(result.total, 5);
    expect(result.dropped, 1);
    expect(result.isUntrustworthy, isFalse);
  });

  test(
    'matches Arabic-Indic digits against ASCII and keeps the source span',
    () {
      const text = 'رقمي ٠٦٦٣١٢٣٤٥٦';
      final result = verifier.verify(text, const [
        RawQuote(quote: '0663123456', category: 'PHONE'),
      ]);

      expect(result.verified, hasLength(1));
      final quote = result.verified.single;
      expect(text.substring(quote.start, quote.end), '٠٦٦٣١٢٣٤٥٦');
    },
  );

  test('matches across whitespace runs and returns the original text', () {
    const text = 'اسمي\nمريم';
    final result = verifier.verify(text, const [
      RawQuote(quote: 'اسمي مريم', category: 'PERSON_NAME'),
    ]);

    expect(result.verified, hasLength(1));
    final quote = result.verified.single;
    expect(text.substring(quote.start, quote.end), 'اسمي\nمريم');
  });

  test('grounds every occurrence of a repeated quote', () {
    const text = 'مريم قالت لمريم';
    final result = verifier.verify(text, const [
      RawQuote(quote: 'مريم', category: 'PERSON_NAME'),
      RawQuote(quote: 'مريم', category: 'PERSON_NAME'),
    ]);

    // Duplicate model items count once, but every source occurrence is grounded
    // so the pseudonymizer cannot leave an identical copy unmasked (A34/A41).
    expect(result.total, 1);
    expect(result.verified, hasLength(2));
    expect(result.verified.map((quote) => quote.start), [0, 11]);
  });

  test('keeps UTF-16 offsets correct around an emoji', () {
    const text = 'hi 😀 مريم';
    final result = verifier.verify(text, const [
      RawQuote(quote: 'مريم', category: 'PERSON_NAME'),
    ]);

    expect(result.verified, hasLength(1));
    final quote = result.verified.single;
    expect(quote.start, 6);
    expect(text.substring(quote.start, quote.end), 'مريم');
  });

  test('an empty reply is not untrustworthy (silence is valid)', () {
    final result = verifier.verify('anything', const []);
    expect(result.total, 0);
    expect(result.dropped, 0);
    expect(result.isUntrustworthy, isFalse);
  });

  test('a blank quote counts as ungrounded', () {
    final result = verifier.verify('anything', const [
      RawQuote(quote: '   ', category: 'PERSON_NAME'),
    ]);
    expect(result.verified, isEmpty);
    expect(result.dropped, 1);
    expect(result.isUntrustworthy, isTrue);
  });
}
