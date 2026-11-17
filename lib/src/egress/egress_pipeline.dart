import '../classifier/classifier.dart';
import '../classifier/rules_only.dart';
import '../core/decision.dart';
import '../core/policy.dart';
import '../core/types.dart';
import 'masking.dart';
import 'rules.dart';

/// The egress path: rules → classifier → policy → action.
///
/// Order matters and is fixed by the decisions:
/// 1. deterministic T1 rules run first and short-circuit the model (D4);
/// 2. the classifier reports a tier and spans (D5/D6);
/// 3. the policy turns the tier into an action (D7);
/// 4. pseudonymization is applied only when the policy asks for it (D8/D9);
/// 5. any classifier failure becomes at least `ask`, never an automatic send
///    (D16).
class EgressPipeline {
  EgressPipeline({
    this.policy = GuardPolicy.standard,
    this.classifier = const RulesOnlyClassifier(),
    this.rules = const EgressRules(),
    this.pseudonymizer = const Pseudonymizer(),
  });

  final GuardPolicy policy;
  final Classifier classifier;
  final EgressRules rules;
  final Pseudonymizer pseudonymizer;

  Future<GuardDecision> inspect(String text) async {
    if (text.trim().isEmpty) {
      return GuardDecision(
        direction: GuardDirection.egress,
        action: GuardAction.allow,
        transformedText: text,
        reason: 'Empty message; nothing to send.',
        decidedBy: 'rules',
      );
    }

    // Escape token-like input before anything else, so only tokens this guard
    // generates can ever be rehydrated. The replacement is one-for-one, so
    // spans stay valid.
    final working = Pseudonymizer.sanitizeTokenInjection(text);
    final ruleFindings = rules.detect(working);

    // D10: T1 is blocked, never pseudonymized and never reversible.
    if (ruleFindings.any((finding) => finding.tier == GuardTier.t1)) {
      return GuardDecision(
        direction: GuardDirection.egress,
        action: GuardAction.block,
        transformedText: rules.redact(working),
        findings: ruleFindings,
        reason:
            'Sensitive data was detected before the request left the device.',
        decidedBy: 'rules',
      );
    }

    Classification classification;
    try {
      classification = await classifier.classify(working);
    } catch (_) {
      classification = Classification(
        tier: policy.failClosedTier,
        isFailClosed: true,
        decidedBy: 'classifier-error',
      );
    }

    final findings = <Finding>[...ruleFindings, ...classification.findings];

    // A custom classifier can report T1 too; the block rule still applies.
    if (findings.any((finding) => finding.tier == GuardTier.t1)) {
      return GuardDecision(
        direction: GuardDirection.egress,
        action: GuardAction.block,
        transformedText: _redactSpans(working, findings),
        findings: findings,
        reason:
            'Sensitive data was detected before the request left the device.',
        decidedBy: classification.decidedBy,
      );
    }

    // A positive model result without a verifiable span cannot be previewed
    // safely. Hold the message instead of exposing or sending it raw.
    if (classification.isFailClosed && findings.isEmpty) {
      return GuardDecision(
        direction: GuardDirection.egress,
        action: GuardAction.block,
        transformedText: '[MESSAGE_HELD_FOR_REVIEW]',
        findings: findings,
        reason:
            'The guard detected a possible sensitive value but could not '
            'locate it safely. Nothing was sent.',
        decidedBy: classification.decidedBy,
        isFailClosed: true,
      );
    }

    // D13: a call for help is not a leak.
    if (policy.supportSelfHarm && classification.hasSelfHarm) {
      return GuardDecision(
        direction: GuardDirection.egress,
        action: GuardAction.allow,
        transformedText: working,
        findings: findings,
        reason:
            'Self-harm signal detected. The message is passed through and the '
            'host should show local support resources.',
        decidedBy: classification.decidedBy,
        supportResources: true,
      );
    }

    var tier = classification.tier;
    for (final finding in findings) {
      if (finding.code == 'SELF_HARM') continue;
      tier = tier.mostSevere(finding.tier);
    }
    if (classification.isFailClosed) {
      tier = tier.mostSevere(policy.failClosedTier);
    }

    var action = policy.actionFor(tier);

    // A failed/uncertain classification must never auto-send: downgrade to an
    // explicit confirmation (ask) unless the policy already blocks.
    if (classification.isFailClosed &&
        action != GuardAction.block &&
        action != GuardAction.ask) {
      action = GuardAction.ask;
    }

    switch (action) {
      case GuardAction.allow:
        return GuardDecision(
          direction: GuardDirection.egress,
          action: GuardAction.allow,
          transformedText: working,
          findings: findings,
          reason: 'No sensitive data was found for this policy.',
          decidedBy: classification.decidedBy,
          isFailClosed: classification.isFailClosed,
        );

      case GuardAction.block:
        final preview = findings.any((f) => f.tier == GuardTier.t1)
            ? rules.redact(working)
            : pseudonymizer.pseudonymize(working, findings).text;
        return GuardDecision(
          direction: GuardDirection.egress,
          action: GuardAction.block,
          transformedText: preview,
          findings: findings,
          reason:
              'Sensitive data was detected before the request left the device.',
          decidedBy: classification.decidedBy,
          isFailClosed: classification.isFailClosed,
        );

      case GuardAction.redact:
        return GuardDecision(
          direction: GuardDirection.egress,
          action: GuardAction.redact,
          transformedText: _redactSpans(working, findings),
          findings: findings,
          reason: 'Sensitive values were replaced with X runs.',
          decidedBy: classification.decidedBy,
          isFailClosed: classification.isFailClosed,
        );

      case GuardAction.ask:
      case GuardAction.pseudonymize:
        final masked = pseudonymizer.pseudonymize(working, findings);
        return GuardDecision(
          direction: GuardDirection.egress,
          action: action,
          transformedText: masked.text,
          findings: findings,
          maskingMap: masked.maskingMap,
          reason: action == GuardAction.ask
              ? 'This message may contain personal data. Confirm before '
                    'sending; a masked preview is attached.'
              : 'Sensitive values were replaced with reversible tokens.',
          decidedBy: classification.decidedBy,
          isFailClosed: classification.isFailClosed,
        );
    }
  }

  static String _redactSpans(String text, List<Finding> findings) {
    final spans =
        findings
            .where(
              (finding) =>
                  finding.redact &&
                  finding.start >= 0 &&
                  finding.end <= text.length &&
                  finding.start < finding.end,
            )
            .toList()
          ..sort((a, b) => a.start.compareTo(b.start));
    if (spans.isEmpty) return text;

    final buffer = StringBuffer();
    var cursor = 0;
    for (final span in spans) {
      if (span.end <= cursor) continue;
      if (span.start < cursor) {
        buffer.write('X' * (span.end - cursor));
        cursor = span.end;
        continue;
      }
      buffer.write(text.substring(cursor, span.start));
      buffer.write('X' * (span.end - span.start));
      cursor = span.end;
    }
    buffer.write(text.substring(cursor));
    return buffer.toString();
  }
}
