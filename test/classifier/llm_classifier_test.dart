import 'package:flutter_test/flutter_test.dart';
import 'package:sycore_guard/sycore_guard.dart';

void main() {
  group('LlmClassifier (parser, no model)', () {
    test('parses tag lines into spans and pseudonymizes them', () async {
      final classifier = LlmClassifier(
        generate: (prompt) async => 'PERSON_NAMED: مريم\nHEALTH: سكري',
      );

      const text = 'مريم عندها سكري';
      final result = await classifier.classify(text);

      expect(result.tier, GuardTier.t2);
      expect(result.isFailClosed, isFalse);
      expect(
        result.findings.map((finding) => finding.code),
        containsAll(<String>['PERSON_NAMED', 'HEALTH']),
      );

      final masked = const Pseudonymizer().pseudonymize(text, result.findings);
      expect(masked.text, '[PERSON_1] عندها [HEALTH_1]');
    });

    test('SAFE does not downgrade a deterministic hit', () async {
      final classifier = LlmClassifier(generate: (prompt) async => 'SAFE');
      final result = await classifier.classify('عندي اكتئاب');
      expect(result.tier, GuardTier.t2);
      expect(result.findings, isNotEmpty);
    });

    test('a tag that cannot be located fails closed', () async {
      final classifier = LlmClassifier(
        generate: (prompt) async => 'PERSON_NAMED: اسم غير موجود',
      );
      final result = await classifier.classify('نص عادي');
      expect(result.isFailClosed, isTrue);
    });

    test('an empty reply fails closed', () async {
      final classifier = LlmClassifier(generate: (prompt) async => '  ');
      final result = await classifier.classify('نص عادي');
      expect(result.isFailClosed, isTrue);
      expect(result.tier, GuardTier.t2);
    });

    test('a thrown generator fails closed', () async {
      final classifier = LlmClassifier(
        generate: (prompt) async => throw StateError('model crashed'),
      );
      final result = await classifier.classify('نص عادي');
      expect(result.isFailClosed, isTrue);
      expect(result.decidedBy, 'model-uncertain');
    });

    test('a lone quote value does not crash the parser', () async {
      final classifier = LlmClassifier(
        generate: (prompt) async => "PERSON_NAMED: '",
      );
      final result = await classifier.classify('نص عادي');
      expect(result.isFailClosed, isTrue);
    });

    test(
      'a fail-closed classifier becomes an ask, never an auto-send',
      () async {
        final guard = SycoreGuard(
          classifier: LlmClassifier(
            generate: (prompt) async => throw StateError('model crashed'),
          ),
        );

        final decision = await guard.check(
          'نص عادي',
          direction: GuardDirection.egress,
        );
        expect(decision.action, GuardAction.block);
        expect(decision.isFailClosed, isTrue);
        expect(decision.transformedText, '[MESSAGE_HELD_FOR_REVIEW]');
      },
    );

    test('the prompt flattens and caps the input', () {
      final classifier = LlmClassifier(generate: (prompt) async => 'SAFE');
      final prompt = classifier.buildPrompt('a\nb' * 2000);
      expect(prompt.contains('\nText: '), isTrue);
      expect(
        prompt.length,
        lessThan(LlmClassifier.instruction.length + 1200 + 8),
      );
    });
  });
}
