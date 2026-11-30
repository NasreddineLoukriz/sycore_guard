import 'package:flutter_test/flutter_test.dart';
import 'package:sycore_guard/sycore_guard.dart';

void main() {
  const arbiter = Arbiter();
  const contact = Finding(
    code: 'CONTACT',
    label: 'Phone number',
    start: 5,
    end: 15,
    tier: GuardTier.t2,
    source: FindingSource.formal,
  );
  const health = Finding(
    code: 'HEALTH',
    label: 'Health information',
    start: 0,
    end: 6,
    tier: GuardTier.t2,
    source: FindingSource.soft,
  );
  const modelName = Finding(
    code: 'PERSON_NAMED',
    label: 'Person',
    start: 0,
    end: 6,
    tier: GuardTier.t3,
    source: FindingSource.model,
    confidence: 0.9,
  );
  const card = Finding(
    code: 'FINANCE',
    label: 'Payment card',
    start: 0,
    end: 16,
    tier: GuardTier.t1,
    source: FindingSource.formal,
  );

  ArbiterOutcome resolve({
    List<Finding> formal = const [],
    List<Finding> soft = const [],
    List<Finding> model = const [],
    GuardContext? context,
    GuardIntent? modelIntent,
    double modelIntentConfidence = 0,
    double classificationConfidence = 1,
    bool isFailClosed = false,
  }) => arbiter.resolve(
    formalFindings: formal,
    softFindings: soft,
    modelFindings: model,
    context: context,
    modelIntent: modelIntent,
    modelIntentConfidence: modelIntentConfidence,
    classificationConfidence: classificationConfidence,
    isFailClosed: isFailClosed,
  );

  test('formal invariant blocks regardless of intent and consent', () {
    final outcome = resolve(
      formal: const [card],
      context: const GuardContext(
        intent: GuardIntent.report,
        consent: Consent.allowContextual,
      ),
    );
    expect(outcome.action, GuardAction.block);
    expect(outcome.reasonCode, GuardReason.invariantBlocked);
  });

  test('ambiguous contextual finding asks with masked disposition', () {
    final outcome = resolve(formal: const [contact]);
    expect(outcome.action, GuardAction.ask);
    expect(outcome.reasonCode, GuardReason.contextualNeedsIntent);
  });

  test('declared intent that does not need the value pseudonymizes', () {
    final outcome = resolve(
      formal: const [contact],
      context: const GuardContext(intent: GuardIntent.report),
    );
    expect(outcome.action, GuardAction.pseudonymize);
    expect(outcome.reasonCode, GuardReason.contextualMasked);
  });

  test('declared verification intent asks for the original value', () {
    final outcome = resolve(
      formal: const [contact],
      context: const GuardContext(intent: GuardIntent.verify),
    );
    expect(outcome.action, GuardAction.ask);
    expect(outcome.reasonCode, GuardReason.contextualNeedsIntent);
  });

  test('explicit consent allows a contextual value', () {
    final outcome = resolve(
      formal: const [contact],
      context: const GuardContext(
        intent: GuardIntent.verify,
        consent: Consent.allowContextual,
      ),
    );
    expect(outcome.action, GuardAction.allow);
    expect(outcome.hostAllowed, isTrue);
  });

  test('model-only findings are capped at ask despite a model intent', () {
    final outcome = resolve(
      model: const [modelName],
      modelIntent: GuardIntent.report,
      modelIntentConfidence: 0.99,
    );
    expect(outcome.action, GuardAction.ask);
    expect(outcome.reasonCode, GuardReason.modelOnlyHeld);
  });

  test(
    'zero classifier confidence fails closed and cannot be consented away',
    () {
      final outcome = resolve(
        formal: const [contact],
        context: const GuardContext(
          intent: GuardIntent.report,
          consent: Consent.allowContextual,
        ),
        classificationConfidence: 0,
      );
      expect(outcome.action, GuardAction.ask);
      expect(outcome.isFailClosed, isTrue);
      expect(outcome.reasonCode, GuardReason.failClosed);
    },
  );

  test('a soft finding without model evidence remains in policy', () {
    final outcome = resolve(soft: const [health]);
    expect(outcome.action, GuardAction.ask);
    expect(outcome.reasonCode, GuardReason.healthNeedsConfirmation);
  });
}
