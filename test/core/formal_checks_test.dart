import 'package:flutter_test/flutter_test.dart';
import 'package:sycore_guard/sycore_guard.dart';

void main() {
  group('formal arithmetic checks', () {
    test('Luhn accepts a valid card and rejects a checksum error', () {
      expect(luhnValid('4111 1111 1111 1111'), isTrue);
      expect(luhnValid('4111 1111 1111 1112'), isFalse);
      expect(luhnValid('123456789012'), isFalse);
    });

    test('IBAN mod-97 accepts a valid value and rejects an invalid one', () {
      expect(ibanValid('GB82 WEST 1234 5698 7654 32'), isTrue);
      expect(ibanValid('GB82 WEST 1234 5698 7654 33'), isFalse);
      expect(ibanValid('GB00 WEST 1234 5698 7654 32'), isFalse);
    });

    test('scanner emits IBAN findings only after mod-97 validation', () {
      const rules = EgressRules();
      final valid = rules.detectFormal(
        'My account is GB82 WEST 1234 5698 7654 32',
      );
      final invalid = rules.detectFormal(
        'My account is GB82 WEST 1234 5698 7654 33',
      );

      expect(valid.map((f) => f.code), contains('FINANCE'));
      expect(invalid, isEmpty);
    });
  });
}
