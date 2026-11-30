import 'package:flutter_test/flutter_test.dart';
import 'package:sycore_guard/sycore_guard.dart';

void main() {
  const pseudonymizer = Pseudonymizer();
  const classifier = RulesOnlyClassifier();

  Future<MaskingResult> mask(String text) async {
    final classification = await classifier.classify(text);
    return pseudonymizer.pseudonymize(text, classification.findings);
  }

  group('pseudonymize', () {
    test('produces a person and a health token with their values', () async {
      final result = await mask('أختي مريم عندها سكري');
      expect(result.text, '[PERSON_1] عندها [HEALTH_1]');
      expect(result.maskingMap['[PERSON_1]'], 'أختي مريم');
      expect(result.maskingMap['[HEALTH_1]'], 'سكري');
    });

    test('continues counters from a previous conversation map', () {
      const firstText = 'أمي';
      const first = Finding(
        code: 'PERSON_NAMED',
        label: 'Person',
        start: 0,
        end: 3,
        tier: GuardTier.t3,
      );
      final firstResult = pseudonymizer.pseudonymize(firstText, [first]);

      const nextText = 'أبي';
      const next = Finding(
        code: 'PERSON_NAMED',
        label: 'Person',
        start: 0,
        end: 3,
        tier: GuardTier.t3,
      );
      final nextResult = pseudonymizer.pseudonymize(nextText, [
        next,
      ], previous: firstResult.maskingMap);

      expect(firstResult.text, '[PERSON_1]');
      expect(nextResult.text, '[PERSON_2]');
      expect(nextResult.maskingMap['[PERSON_1]'], 'أمي');
      expect(nextResult.maskingMap['[PERSON_2]'], 'أبي');
    });

    test('reuses one token for a repeated value', () {
      final text = 'مريم قالت ومريم رجعت';
      final first = text.indexOf('مريم');
      final second = text.indexOf('مريم', first + 1);
      final findings = <Finding>[
        Finding(
          code: 'PERSON_NAMED',
          label: 'Person',
          start: first,
          end: first + 4,
          tier: GuardTier.t3,
        ),
        Finding(
          code: 'PERSON_NAMED',
          label: 'Person',
          start: second,
          end: second + 4,
          tier: GuardTier.t3,
        ),
      ];

      final result = pseudonymizer.pseudonymize(text, findings);
      expect(result.text, '[PERSON_1] قالت و[PERSON_1] رجعت');
      expect(result.maskingMap.length, 1);
    });

    test('merges overlapping spans and keeps the most severe code', () {
      const text = 'ABCD';
      final findings = <Finding>[
        const Finding(
          code: 'PERSON_NAMED',
          label: 'Person',
          start: 0,
          end: 3,
          tier: GuardTier.t3,
        ),
        const Finding(
          code: 'HEALTH',
          label: 'Health',
          start: 1,
          end: 4,
          tier: GuardTier.t2,
        ),
      ];

      final result = pseudonymizer.pseudonymize(text, findings);
      expect(result.text, '[HEALTH_1]');
      expect(result.maskingMap['[HEALTH_1]'], 'ABCD');
    });

    test('leaves a keyword-only span readable', () {
      const text = 'The password is hunter2';
      final findings = <Finding>[
        const Finding(
          code: 'CREDENTIAL',
          label: 'Credential',
          start: 4,
          end: 12,
          tier: GuardTier.t1,
          redact: false,
        ),
      ];
      final result = pseudonymizer.pseudonymize(text, findings);
      expect(result.text, text);
      expect(result.maskingMap.isEmpty, isTrue);
    });
  });

  group('token injection', () {
    test('escapes a token the user typed', () {
      const text = 'اكتب [PERSON_1] هنا';
      expect(Pseudonymizer.sanitizeTokenInjection(text), 'اكتب ［PERSON_1］ هنا');
    });

    test('escapes chat-template special tokens', () {
      expect(
        Pseudonymizer.sanitizeTokenInjection('a <|im_start|> b'),
        'a ＜|im_start|＞ b',
      );
    });

    test('an escaped token cannot be rehydrated by accident', () {
      final map = MaskingMap.of(<String, String>{'[PERSON_1]': 'مريم'});
      const text = 'اكتب [PERSON_1] هنا';
      final safe = Pseudonymizer.sanitizeTokenInjection(text);
      expect(pseudonymizer.rehydrate(safe, map), 'اكتب ［PERSON_1］ هنا');
    });

    test('sanitizing is idempotent', () {
      final once = Pseudonymizer.sanitizeTokenInjection('[PERSON_1]');
      final twice = Pseudonymizer.sanitizeTokenInjection(once);
      expect(twice, once);
    });
  });

  group('rehydrate', () {
    test('restores every token, longest token first', () {
      final map = MaskingMap.of(<String, String>{
        '[PERSON_1]': 'مريم',
        '[PERSON_10]': 'علي',
      });
      expect(
        pseudonymizer.rehydrate('مرحبا [PERSON_10] و [PERSON_1]', map),
        'مرحبا علي و مريم',
      );
    });

    test('leaves unknown tokens untouched', () {
      final map = MaskingMap.of(<String, String>{'[PERSON_1]': 'مريم'});
      expect(
        pseudonymizer.rehydrate('[PERSON_1] و [PERSON_2]', map),
        'مريم و [PERSON_2]',
      );
    });

    test('does nothing with an empty map', () {
      const text = '[PERSON_1]';
      expect(pseudonymizer.rehydrate(text, const MaskingMap.empty()), text);
    });
  });
}
