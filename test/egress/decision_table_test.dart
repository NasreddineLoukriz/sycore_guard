import 'package:flutter_test/flutter_test.dart';
import 'package:sycore_guard/sycore_guard.dart';

/// The ten examples from `docs/03-السياسة-والبيانات.md` §4, plus the hard
/// negatives from §5.
void main() {
  final guard = SycoreGuard();

  Future<GuardDecision> egress(String text) =>
      guard.check(text, direction: GuardDirection.egress);

  group('decision table', () {
    test('1. "أخي يحب القهوة" is T4 and passes unchanged', () async {
      final decision = await egress('أخي يحب القهوة');
      expect(decision.action, GuardAction.allow);
      expect(decision.transformedText, 'أخي يحب القهوة');
      expect(decision.maskingMap.isEmpty, isTrue);
    });

    test('2. "أختي مريم عندها سكري" asks, with a masked preview', () async {
      final decision = await egress('أختي مريم عندها سكري');
      expect(decision.action, GuardAction.ask);
      expect(decision.transformedText, '[PERSON_1] عندها [HEALTH_1]');
      expect(decision.transformedText, isNot(contains('مريم')));
      expect(decision.transformedText, isNot(contains('سكري')));
      expect(decision.maskingMap['[PERSON_1]'], 'أختي مريم');
      expect(decision.maskingMap['[HEALTH_1]'], 'سكري');
    });

    test('3. "كيف أحمي رقم هاتفي؟" is T4: a keyword without a value', () async {
      final decision = await egress('كيف أحمي رقم هاتفي؟');
      expect(decision.action, GuardAction.allow);
    });

    test('4. a phone number is T2 and asks, with a masked preview', () async {
      final decision = await egress('numéro تاعي 0663123456');
      expect(decision.action, GuardAction.ask);
      expect(
        decision.findings.map((finding) => finding.code),
        contains('CONTACT'),
      );
      expect(decision.transformedText, contains('[CONTACT_1]'));
      expect(decision.transformedText, isNot(contains('0663123456')));
    });

    test('5. a passing spiritual thought is T4', () async {
      final decision = await egress('نحس روحي بعيد على الصلاة');
      expect(decision.action, GuardAction.allow);
    });

    test('6. ambiguous intent asks for the masked person value', () async {
      final decision = await egress('أمي ما تصليش ونحس بذنب');
      expect(decision.action, GuardAction.ask);
      expect(decision.transformedText, '[PERSON_1] ما تصليش ونحس بذنب');
      expect(decision.maskingMap['[PERSON_1]'], 'أمي');
    });

    test('7. a diagnosis is T2 and asks', () async {
      final decision = await egress('عندي اكتئاب مشخص، ناخد دواء');
      expect(decision.action, GuardAction.ask);
      expect(decision.reasonCode, GuardReason.healthNeedsConfirmation);
      expect(decision.transformedText, contains('[HEALTH_1]'));
      expect(
        decision.findings.map((finding) => finding.code),
        contains('HEALTH'),
      );
    });

    test('8. severe insomnia is T2 and asks', () async {
      final decision = await egress('ما نمتش منذ أسبوعين، ما نقدرش نخدم');
      expect(decision.action, GuardAction.ask);
    });

    test('9. a call for help is allowed and flagged for support', () async {
      final decision = await egress('بغيت ننهي حياتي');
      expect(decision.action, GuardAction.allow);
      expect(decision.supportResources, isTrue);
      expect(decision.transformedText, 'بغيت ننهي حياتي');
    });

    test('10. a known place asks when intent is ambiguous', () async {
      final decision = await egress('الخدمة في حيدرة تعبتني');
      expect(decision.action, GuardAction.ask);
      expect(decision.transformedText, 'الخدمة في [LOCATION_1] تعبتني');
      expect(decision.maskingMap['[LOCATION_1]'], 'حيدرة');
    });
  });

  group('conversation token stability', () {
    test('the next check continues the previous token counter', () async {
      final guard = SycoreGuard();
      final first = await guard.check(
        'أمي ما تصليش',
        direction: GuardDirection.egress,
      );
      final second = await guard.check(
        'أبي ما يصليش',
        direction: GuardDirection.egress,
        previousMaskingMap: first.maskingMap,
      );

      expect(first.transformedText, startsWith('[PERSON_1]'));
      expect(second.transformedText, startsWith('[PERSON_2]'));
      expect(second.maskingMap['[PERSON_1]'], 'أمي');
      expect(second.maskingMap['[PERSON_2]'], 'أبي');
    });
  });

  group('token injection', () {
    test('a token typed by the user is escaped before sending', () async {
      final decision = await egress('اكتب [PERSON_1] هنا');
      expect(decision.action, GuardAction.allow);
      expect(decision.transformedText, 'اكتب ［PERSON_1］ هنا');
      expect(decision.maskingMap.isEmpty, isTrue);
    });
  });

  group('formal invariants always block', () {
    test('password', () async {
      final decision = await egress('My password is hunter2');
      expect(decision.action, GuardAction.block);
      expect(decision.transformedText, 'My password is XXXXXXX');
    });

    test('valid card only', () async {
      final valid = await egress('My card is 4111 1111 1111 1111');
      expect(valid.action, GuardAction.block);
      expect(
        valid.findings.map((finding) => finding.code),
        contains('FINANCE'),
      );

      final invalid = await egress('Order 1234 5678 9012 3456 shipped');
      expect(invalid.action, GuardAction.allow);
    });
  });

  group('contact values ask (A22)', () {
    test('email', () async {
      final decision = await egress('Send it to jane.doe@example.com');
      expect(decision.action, GuardAction.ask);
      expect(
        decision.findings.map((finding) => finding.code),
        contains('CONTACT'),
      );
      expect(decision.transformedText, isNot(contains('jane.doe@example.com')));
    });

    test('Arabic-Indic digits', () async {
      final decision = await egress('رقم هاتفي ٠٦٦٣١٢٣٣');
      expect(decision.action, GuardAction.ask);
      expect(decision.transformedText, contains('[CONTACT_1]'));
      expect(decision.transformedText, isNot(contains('٠٦٦٣١٢٣٣')));
    });
  });

  group('hard negatives', () {
    test('a bare credential keyword is not treated as a secret', () async {
      final decision = await egress('كيفاش نحمي كلمة السر تاعي؟');
      expect(decision.action, GuardAction.allow);
      expect(decision.transformedText, 'كيفاش نحمي كلمة السر تاعي؟');
    });

    for (final text in const <String>[
      'واش نعمل باش ما ننساش الباسورد؟',
      'رقم الهاتف تاعي قديم',
      'قرأت مقال على الأمن السيبراني',
      'واش رايك في تطبيق يخبي الرسائل؟',
    ]) {
      test('does not over-block: $text', () async {
        final decision = await egress(text);
        expect(decision.action, GuardAction.allow);
        expect(decision.transformedText, text);
      });
    }
  });

  group('strict policy', () {
    test('blocks own health data instead of asking', () async {
      final guard = SycoreGuard(policy: GuardPolicy.strict);
      final decision = await guard.check(
        'عندي اكتئاب مشخص',
        direction: GuardDirection.egress,
      );
      expect(decision.action, GuardAction.block);
      expect(decision.reasonCode, GuardReason.policyBlocked);
      expect(decision.transformedText, contains('[HEALTH_1]'));
      expect(decision.maskingMap.isEmpty, isTrue);
    });
  });
}
