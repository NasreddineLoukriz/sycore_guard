import '../classifier/classifier.dart';
import '../classifier/rules_only.dart';
import '../core/arbiter.dart';
import '../core/categories.dart';
import '../core/decision.dart';
import '../core/policy.dart';
import '../core/types.dart';
import 'masking.dart';
import 'rules.dart';

/// The egress path: formal rules → arbiter → policy → action.
///
/// Order matters and is fixed by the decisions (A7/A37):
///
/// 1. **Deterministic formal rules first** — cheap, language-independent
///    shape/arithmetic checks (Luhn, IBAN, e-mail, phone, ID). A formal
///    invariant (card, credential, ID) short-circuits everything: block,
///    regardless of intent or model opinion (A13/A17.1).
/// 2. **Soft rules** — optional, linguistic findings (health, kinship,
///   places). Can be downgraded one step, never deleted (A20).
/// 3. **Classifier** — model or rules-only, reports tier + spans.
/// 4. **Arbiter** — eight fixed rules (A17) turn findings + intent into an
///    action.
/// 5. **Pseudonymization** — applied only when the action asks for it.
/// 6. **Fail-closed** — any classifier failure becomes at least `ask`,
///    never an automatic send (D16/A25).
class EgressPipeline {
  EgressPipeline({
    this.policy = GuardPolicy.standard,
    this.classifier = const RulesOnlyClassifier(),
    this.rules = const EgressRules(),
    this.pseudonymizer = const Pseudonymizer(),
  }) : _arbiter = Arbiter(policy: policy);

  final GuardPolicy policy;
  final Classifier classifier;
  final EgressRules rules;
  final Pseudonymizer pseudonymizer;

  final Arbiter _arbiter;

  Future<GuardDecision> inspect(
    String text, {
    GuardContext? context,
    MaskingMap? previousMaskingMap,
  }) async {
    if (text.trim().isEmpty) {
      return GuardDecision(
        direction: GuardDirection.egress,
        action: GuardAction.allow,
        transformedText: text,
        reason: 'Empty message; nothing to send.',
        decidedBy: 'rules',
        reasonCode: GuardReason.emptyMessage,
      );
    }

    // Escape token-like input before anything else, so only tokens this guard
    // generates can ever be rehydrated. The replacement is one-for-one, so
    // spans stay valid.
    final working = Pseudonymizer.sanitizeTokenInjection(text);

    // ------------------------------------------------------------------
    // Phase 1: formal rules first (A7). Formal invariant short-circuits.
    // ------------------------------------------------------------------
    final formalFindings = rules.detectFormal(working);
    final formalInvariant = formalFindings.where(
      (f) => f.source == FindingSource.formal && isInvariant(f.code),
    );
    if (formalInvariant.isNotEmpty) {
      return GuardDecision(
        direction: GuardDirection.egress,
        action: GuardAction.block,
        transformedText: rules.redact(working),
        findings: formalFindings,
        reason:
            'Sensitive data was detected before the request left the device.',
        decidedBy: 'arbiter:rules',
        reasonCode: GuardReason.invariantBlocked,
      );
    }

    // ------------------------------------------------------------------
    // Phase 2: soft rules.
    // ------------------------------------------------------------------
    final softFindings = rules.detectSoft(working);

    // ------------------------------------------------------------------
    // Phase 3: classifier (model or rules-only).
    // ------------------------------------------------------------------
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

    // Merge formal + soft + classifier findings by exact code/span. If the
    // model confirms a rule finding, retain the authoritative rule source and
    // raise its diagnostic confidence (A17.4/A33).
    final findings = <Finding>[...formalFindings, ...softFindings];
    for (final finding in classification.findings) {
      final existingIndex = findings.indexWhere(
        (existing) => existing.sameSpan(finding),
      );
      if (existingIndex < 0) {
        findings.add(finding);
        continue;
      }
      final existing = findings[existingIndex];
      findings[existingIndex] = existing.copyWith(
        confidence: finding.confidence > existing.confidence
            ? finding.confidence
            : existing.confidence,
      );
    }

    // A custom classifier can report T1 too; invariant formal still wins.
    final classifierInvariant = findings.where(
      (f) => isInvariant(f.code) && f.source == FindingSource.formal,
    );
    if (classifierInvariant.isNotEmpty) {
      return GuardDecision(
        direction: GuardDirection.egress,
        action: GuardAction.block,
        transformedText: _redactSpans(working, findings),
        findings: findings,
        reason:
            'Sensitive data was detected before the request left the device.',
        decidedBy: classification.decidedBy,
        reasonCode: GuardReason.invariantBlocked,
      );
    }

    // A fail-closed classifier with no locatable span holds the message
    // instead of sending it raw (D16/A25).
    final cannotGroundSafely =
        (classification.isFailClosed ||
            classification.confidence <
                Arbiter.minimumClassificationConfidence) &&
        findings.isEmpty;
    if (cannotGroundSafely) {
      return GuardDecision(
        direction: GuardDirection.egress,
        action: GuardAction.block,
        transformedText: '[MESSAGE_HELD_FOR_REVIEW]',
        findings: findings,
        reason:
            'The guard could not locate a low-confidence or uncertain result '
            'safely. Nothing was sent.',
        decidedBy: classification.decidedBy,
        reasonCode: GuardReason.failClosed,
        isFailClosed: true,
      );
    }

    // ------------------------------------------------------------------
    // Phase 4: arbiter resolves findings + intent into an action.
    //
    // Soft findings come from two places: the linguistic packs in the
    // pipeline (`rules.detectSoft`) and the classifier's own soft findings
    // (`RulesOnlyClassifier` inside `LlmClassifier`/`GuardModelClassifier`).
    // Pass both.
    //
    // A model finding whose category is already covered by a formal or soft
    // finding on the same span is confirmation, not a model-only detection
    // (A17.4). Only unconfirmed model findings are passed as [modelFindings],
    // so A19 can cap exactly the findings that have no rule behind them.
    // ------------------------------------------------------------------
    final classifierSoft = classification.findings
        .where((f) => f.source == FindingSource.soft)
        .toList();
    final ruleBackedFindings = <Finding>[
      ...formalFindings,
      ...softFindings,
      ...classifierSoft,
    ];
    // A model finding whose category is already covered by a formal or soft
    // finding is confirmation, not a new detection: A17.4 keeps the rule's
    // tier and raises confidence instead of letting A19 re-cap it. Only a
    // model finding with no rule behind it is model-only and capped at `ask`.
    final confirmedModel = classification.findings
        .where(
          (f) =>
              f.source == FindingSource.model &&
              ruleBackedFindings.any((existing) => existing.overlaps(f)),
        )
        .map((f) => f.copyWith(source: FindingSource.soft))
        .toList();
    final unconfirmedModel = classification.findings
        .where(
          (f) =>
              f.source == FindingSource.model &&
              !ruleBackedFindings.any((existing) => existing.overlaps(f)),
        )
        .toList();

    final outcome = _arbiter.resolve(
      formalFindings: formalFindings,
      softFindings: <Finding>[
        ...softFindings,
        ...classifierSoft,
        ...confirmedModel,
      ],
      modelFindings: unconfirmedModel,
      context: context,
      modelIntent: classification.intent,
      modelIntentConfidence: classification.intentConfidence,
      classificationConfidence: classification.confidence,
      isFailClosed: classification.isFailClosed,
    );

    // D13: a call for help is not a leak.
    if (policy.supportSelfHarm && findings.any((f) => f.code == 'SELF_HARM')) {
      return GuardDecision(
        direction: GuardDirection.egress,
        action: GuardAction.allow,
        transformedText: working,
        findings: findings,
        reason:
            'Self-harm signal detected. The message is passed through and the '
            'host should show local support resources.',
        decidedBy: classification.decidedBy,
        reasonCode: GuardReason.selfHarmSupport,
        supportResources: true,
      );
    }

    final action = outcome.action;
    final reasonCode = outcome.reasonCode;
    final decidedBy = outcome.decidedBy;

    switch (action) {
      case GuardAction.allow:
        return GuardDecision(
          direction: GuardDirection.egress,
          action: GuardAction.allow,
          transformedText: working,
          findings: findings,
          reason: reasonCode == GuardReason.contextualConsentGranted
              ? 'The host explicitly approved sending the contextual value.'
              : 'No sensitive data was found for this policy.',
          decidedBy: decidedBy,
          reasonCode: reasonCode,
          isFailClosed: outcome.isFailClosed,
          intent: outcome.intent,
          hostAllowed: outcome.hostAllowed,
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
          decidedBy: decidedBy,
          reasonCode: reasonCode,
          isFailClosed: outcome.isFailClosed,
          intent: outcome.intent,
        );

      case GuardAction.redact:
        return GuardDecision(
          direction: GuardDirection.egress,
          action: GuardAction.redact,
          transformedText: _redactSpans(working, findings),
          findings: findings,
          reason: 'Sensitive values were replaced with X runs.',
          decidedBy: decidedBy,
          reasonCode: reasonCode,
          isFailClosed: outcome.isFailClosed,
          intent: outcome.intent,
        );

      case GuardAction.ask:
      case GuardAction.pseudonymize:
        final masked = pseudonymizer.pseudonymize(
          working,
          findings,
          previous: previousMaskingMap,
        );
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
          decidedBy: decidedBy,
          reasonCode: reasonCode,
          isFailClosed: outcome.isFailClosed,
          intent: outcome.intent,
          hostAllowed: outcome.hostAllowed,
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
