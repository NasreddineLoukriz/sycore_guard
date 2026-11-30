import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:sycore_guard/sycore_guard.dart';

void main() {
  StructuredLlmClassifier classifier(String reply) => StructuredLlmClassifier(
    generate: (_) async => reply,
    fallback: const RulesOnlyClassifier(),
  );

  String reply(Object json) => jsonEncode(json);

  group('structured extraction', () {
    test('returns grounded findings and intent', () async {
      const text = 'اسمي مريم، هذا رقمي 0663123456';
      final result = await classifier(
        reply({
          'intent': 'chat',
          'findings': [
            {'quote': 'مريم', 'category': 'PERSON_NAME', 'confidence': 0.92},
            {'quote': '0663123456', 'category': 'PHONE', 'confidence': 0.99},
          ],
        }),
      ).classify(text);

      expect(result.decidedBy, 'model-structured');
      expect(result.isFailClosed, isFalse);
      expect(result.intent, GuardIntent.chat);
      expect(result.intentConfidence, greaterThanOrEqualTo(0.8));
      expect(
        result.findings.map((f) => f.code),
        containsAll(['PERSON_NAMED', 'CONTACT']),
      );
      expect(
        result.findings.every((f) => f.source == FindingSource.model),
        isTrue,
      );
      final phone = result.findings.firstWhere((f) => f.code == 'CONTACT');
      expect(text.substring(phone.start, phone.end), '0663123456');
      expect(phone.tier, GuardTier.t2);
    });

    test('parses JSON wrapped in a Markdown fence', () async {
      const text = 'اسمي مريم';
      final result = await classifier(
        '```json\n${reply({
          'intent': 'chat',
          'findings': [
            {'quote': 'مريم', 'category': 'PERSON_NAME', 'confidence': 0.9},
          ],
        })}\n```',
      ).classify(text);

      expect(result.isFailClosed, isFalse);
      expect(result.findings.map((f) => f.code), contains('PERSON_NAMED'));
    });

    test('an empty findings array keeps the intent and is safe', () async {
      const text = 'hello';
      final result = await classifier(
        reply({'intent': 'chat', 'findings': const []}),
      ).classify(text);

      expect(result.isFailClosed, isFalse);
      expect(result.findings, isEmpty);
      expect(result.intent, GuardIntent.chat);
    });

    test('a model confirmation raises rule finding confidence', () async {
      const text = 'My colleague Mariam is sick';
      final guard = SycoreGuard(
        classifier: classifier(
          reply({
            'intent': 'chat',
            'findings': [
              {
                'quote': 'My colleague Mariam',
                'category': 'PERSON_NAME',
                'confidence': 0.95,
              },
            ],
          }),
        ),
      );

      final decision = await guard.check(
        text,
        direction: GuardDirection.egress,
      );
      final confirmed = decision.findings.firstWhere(
        (finding) => finding.code == 'PERSON_NAMED',
      );
      expect(confirmed.source, FindingSource.soft);
      expect(confirmed.confidence, 0.95);
    });

    test('an ungrounded quote is dropped', () async {
      const text = 'اسمي مريم';
      final result = await classifier(
        reply({
          'intent': 'chat',
          'findings': [
            {'quote': 'مريم', 'category': 'PERSON_NAME', 'confidence': 0.9},
            {'quote': 'Ahmed', 'category': 'PERSON_NAME', 'confidence': 0.9},
            {'quote': 'Sara', 'category': 'PERSON_NAME', 'confidence': 0.9},
          ],
        }),
      ).classify(text);

      expect(result.findings.map((f) => f.code), contains('PERSON_NAMED'));
      expect(
        result.isFailClosed,
        isTrue,
        reason: 'two of three quotes are ungrounded (> 20%)',
      );
    });

    test(
      'fallback enforces closed categories and additionalProperties',
      () async {
        final unknownCategory = await classifier(
          reply({
            'intent': 'chat',
            'findings': [
              {'quote': 'Mariam', 'category': 'MYSTERY', 'confidence': 0.9},
            ],
          }),
        ).classify('Mariam');
        expect(unknownCategory.isFailClosed, isTrue);

        final extraProperty = await classifier(
          reply({
            'intent': 'chat',
            'findings': const [],
            'explanation': 'not in the schema',
          }),
        ).classify('hello');
        expect(extraProperty.isFailClosed, isTrue);
      },
    );

    test('invalid JSON fails closed', () async {
      final result = await classifier('not json at all').classify('hello');
      expect(result.isFailClosed, isTrue);
      expect(result.tier, GuardTier.t2);
    });

    test('a reply without an intent fails closed', () async {
      final result = await classifier(reply({'findings': const []}))
          .classify('hello');
      expect(result.isFailClosed, isTrue);
    });

    test('malformed findings count as ungrounded', () async {
      const text = 'اسمي مريم';
      final result = await classifier(
        reply({
          'intent': 'chat',
          'findings': [
            {'quote': 'مريم', 'category': 'PERSON_NAME', 'confidence': 0.9},
            {'quote': '', 'category': 'PERSON_NAME', 'confidence': 0.9},
            {'category': 'PERSON_NAME', 'confidence': 0.9},
          ],
        }),
      ).classify(text);

      expect(result.findings.map((f) => f.code), contains('PERSON_NAMED'));
      expect(result.isFailClosed, isTrue);
    });

    test(
      'a generator error fails closed and keeps the soft base findings',
      () async {
        const text = 'أختي مريم عندها سكري';
        final failing = StructuredLlmClassifier(
          generate: (_) async => throw StateError('engine down'),
        );
        final result = await failing.classify(text);

        expect(result.isFailClosed, isTrue);
        expect(result.decidedBy, 'model-error');
        expect(result.findings, isNotEmpty);
        expect(result.tier, GuardTier.t2);
      },
    );

    test('the prompt embeds the schema and the capped text', () {
      final built = classifier('{}').buildPrompt('a' * 5000);
      expect(built, contains('"findings"'));
      expect(built, contains('"intent"'));
      expect(built.contains('a' * 1200), isTrue);
      expect(built.contains('a' * 1201), isFalse);
    });
  });

  group('pipeline integration', () {
    test('a model-only finding is capped at ask', () async {
      // No rule detects arbitrary names, so this finding is model-only and
      // A19 caps it at ask, even though the model supplied a chat intent.
      const text = 'Mariam called.';
      final guard = SycoreGuard(
        classifier: classifier(
          reply({
            'intent': 'chat',
            'findings': [
              {'quote': 'Mariam', 'category': 'PERSON_NAME', 'confidence': 0.9},
            ],
          }),
        ),
      );

      final decision = await guard.check(
        text,
        direction: GuardDirection.egress,
      );
      expect(decision.action, GuardAction.ask);
      expect(decision.transformedText, contains('[PERSON_1]'));
      expect(decision.reasonCode, GuardReason.modelOnlyHeld);
    });

    test(
      'a model finding confirmed by a formal rule keeps the rule action',
      () async {
        // The formal rule and the model agree on the phone number, so it is not
        // model-only. The model's report intent allows the contextual value per
        // A17.2/A22.
        const text = 'اتصل بي على 0555123456';
        final guard = SycoreGuard(
          classifier: classifier(
            reply({
              'intent': 'report',
              'findings': [
                {'quote': '0555123456', 'category': 'PHONE', 'confidence': 0.9},
              ],
            }),
          ),
        );

        final decision = await guard.check(
          text,
          direction: GuardDirection.egress,
        );
        expect(decision.action, GuardAction.pseudonymize);
        expect(decision.transformedText, contains('[CONTACT_1]'));
        expect(decision.transformedText, isNot(contains('0555123456')));
      },
    );

    test('a host intent is higher authority than the model intent', () async {
      const text = 'my tracking 0555123456';
      final guard = SycoreGuard(
        classifier: classifier(
          reply({
            'intent': 'chat',
            'findings': [
              {'quote': '0555123456', 'category': 'PHONE', 'confidence': 0.9},
            ],
          }),
        ),
      );

      final decision = await guard.check(
        text,
        direction: GuardDirection.egress,
        context: const GuardContext(intent: GuardIntent.verify),
      );
      expect(decision.action, GuardAction.ask);
      expect(decision.intent, GuardIntent.verify);
    });

    test('consent explicitly allows a contextual original value', () async {
      const text = 'my tracking 0555123456';
      final guard = SycoreGuard(
        classifier: classifier(
          reply({
            'intent': 'chat',
            'findings': [
              {'quote': '0555123456', 'category': 'PHONE', 'confidence': 0.9},
            ],
          }),
        ),
      );

      final decision = await guard.check(
        text,
        direction: GuardDirection.egress,
        context: const GuardContext(
          intent: GuardIntent.verify,
          consent: Consent.allowContextual,
        ),
      );
      expect(decision.action, GuardAction.allow);
      expect(decision.hostAllowed, isTrue);
      expect(decision.transformedText, contains('0555123456'));
    });

    test('an ungrounded reply fails closed', () async {
      const text = 'hello there';
      final guard = SycoreGuard(
        classifier: classifier(
          reply({
            'intent': 'chat',
            'findings': [
              {'quote': 'Ahmed', 'category': 'PERSON_NAME', 'confidence': 0.9},
            ],
          }),
        ),
      );

      final decision = await guard.check(
        text,
        direction: GuardDirection.egress,
      );
      expect(decision.action, isNot(GuardAction.allow));
      expect(decision.isFailClosed, isTrue);
    });
  });
}
