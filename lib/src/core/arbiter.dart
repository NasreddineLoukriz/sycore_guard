import '../core/categories.dart';
import '../core/decision.dart';
import '../core/policy.dart';
import '../core/types.dart';

/// The outcome of [Arbiter.resolve]: the action the guard should take and the
/// machine-readable reason behind it.
class ArbiterOutcome {
  const ArbiterOutcome({
    required this.action,
    required this.reasonCode,
    required this.decidedBy,
    this.hostAllowed = false,
    this.isFailClosed = false,
    this.intent,
  });

  final GuardAction action;
  final GuardReason reasonCode;
  final String decidedBy;
  final bool hostAllowed;
  final bool isFailClosed;

  /// The intent actually used (host-declared or model-inferred), for auditing
  /// (A14).
  final GuardIntent? intent;
}

/// The arbiter: eight fixed rules (A17) that turn findings + intent into a
/// decision, independent of any model.
///
/// Order is fixed and matters:
///
/// 1. Formal + invariant → `block` (ignore intent and model)          A17.1, A13
/// 2. Contextual + declared intent (host or high-confidence LLM) → `allow`  A17.2
/// 3. Contextual + ambiguous intent → `ask` (masked text)             A17.3
/// 4. Soft + model agrees on the same span → keep, raise confidence   A17.4
/// 5. Soft + model silent → keep (no downgrade)                       A17.5, A18
/// 6. Soft + LLM negates with high confidence → downgrade one step    A17.6, A20
/// 7. Model-only finding → capped at `ask`                            A17.7, A19
/// 8. Conflict on same span → A11 authority order, never below `ask`  A17.8
///
/// Silent ≠ negates: an absent detection never downgrades (A18).
class Arbiter {
  const Arbiter({this.policy = GuardPolicy.standard});

  final GuardPolicy policy;

  /// Resolves one check into an [ArbiterOutcome].
  ///
  /// [formalFindings] run first (A7). [modelFindings] come from the structured
  /// extractor (Phase 2) or are empty in Phase 1. [context.intent] is per-call
  /// (A3); [context.consent] closes the ask→approve→send loop (A23).
  ArbiterOutcome resolve({
    required List<Finding> formalFindings,
    required List<Finding> softFindings,
    required List<Finding> modelFindings,
    GuardContext? context,
    GuardIntent? modelIntent,
    double modelIntentConfidence = 0,
    double classificationConfidence = 1,
    bool isFailClosed = false,
  }) {
    // ------------------------------------------------------------------
    // RULE 1: Formal + invariant → block (A17.1, A13).
    // Intent and model opinion never override an invariant finding confirmed
    // by a formal rule.
    // ------------------------------------------------------------------
    final invariantFormal = formalFindings.where((f) => isInvariant(f.code));
    if (invariantFormal.isNotEmpty) {
      return const ArbiterOutcome(
        action: GuardAction.block,
        reasonCode: GuardReason.invariantBlocked,
        decidedBy: 'arbiter:rules',
      );
    }

    // Merge all findings (SELF_HARM handled by the pipeline).
    final all = <Finding>[...formalFindings, ...softFindings, ...modelFindings];

    final intent =
        context?.intent ??
        ((modelIntent != null && modelIntentConfidence >= _modelIntentThreshold)
            ? modelIntent
            : null);
    final intentFromHost = context?.intent != null;
    final hasConsent = context?.consent != null;

    // ------------------------------------------------------------------
    // Determine the most severe tier among non-self-harm findings.
    // ------------------------------------------------------------------
    var tier = GuardTier.t4;
    for (final finding in all) {
      if (finding.code == 'SELF_HARM') continue;
      tier = tier.mostSevere(finding.tier);
    }

    // Start from the policy's tier→action mapping.
    var action = policy.actionFor(tier);
    var reasonCode = _reasonCodeFor(action, all);
    var decidedBy = 'arbiter:rules';

    final hasContextual = all.any(
      (finding) => categoryOf(finding.code) == FindingCategory.contextual,
    );

    // ------------------------------------------------------------------
    // RULE 2: Contextual + declared intent → choose the safe disposition
    // from A22. Intent that needs the value asks; intent that does not need it
    // pseudonymizes. A23 consent is the only path that deliberately sends the
    // original contextual value. Invariants were already handled by rule 1.
    // ------------------------------------------------------------------
    if (hasContextual && intent != null && !intentNeedsValue(intent)) {
      action = GuardAction.pseudonymize;
      reasonCode = GuardReason.contextualMasked;
      decidedBy = _intentDecidedBy(intent, intentFromHost);
    } else if (hasContextual && intent != null && intentNeedsValue(intent)) {
      action = GuardAction.ask;
      reasonCode = GuardReason.contextualNeedsIntent;
      decidedBy = _intentDecidedBy(intent, intentFromHost);
    } else if (hasContextual && intent == null) {
      // Ambiguous intent requires confirmation, even when the default tier
      // policy would pseudonymize (A17.3).
      action = GuardAction.ask;
      reasonCode = GuardReason.contextualNeedsIntent;
      decidedBy = 'arbiter:cue';
    }

    // ------------------------------------------------------------------
    // RULE 7: Model-only → capped at `ask` (A17.7, A19).
    // A model-only finding can never directly block, except a Luhn-validated
    // card (which is formal, not model-only, so it never reaches here).
    // A19: a model-only finding is capped at `ask`, even when the model
    // supplied a high-confidence intent. A host intent or explicit consent is
    // higher authority (A11/A23) and may still allow.
    // ------------------------------------------------------------------
    // The pipeline passes only model findings with no overlapping rule
    // confirmation. Other unrelated soft findings in the same sentence do not
    // turn this into a rule-backed model result (A19).
    final modelOnly = modelFindings.isNotEmpty;

    if (modelOnly && !intentFromHost && !hasConsent) {
      action = GuardAction.ask;
      reasonCode = GuardReason.modelOnlyHeld;
      decidedBy = 'arbiter:model-only';
    }

    // Consent upgrades `ask` → `allow` (A23).
    if (hasConsent && action == GuardAction.ask) {
      action = GuardAction.allow;
      reasonCode = GuardReason.contextualConsentGranted;
      decidedBy = 'arbiter:host-consent';
    }

    // A23: explicit host consent completes the ask → approve → send cycle for
    // contextual values, including model-only values. It cannot reach the
    // formal-invariant path above and is still constrained by fail-closed.
    if (hasConsent && hasContextual) {
      action = GuardAction.allow;
      reasonCode = GuardReason.contextualConsentGranted;
      decidedBy = 'arbiter:host-consent';
    }

    final missingClassificationConfidence =
        !classificationConfidence.isFinite ||
        classificationConfidence <= minimumClassificationConfidence ||
        classificationConfidence > 1;
    final mustFailClosed = isFailClosed || missingClassificationConfidence;

    // Fail-closed: a failure or low-confidence classification must never
    // auto-send (A25/A33).
    if (mustFailClosed &&
        action != GuardAction.block &&
        action != GuardAction.ask) {
      action = GuardAction.ask;
      reasonCode = GuardReason.failClosed;
      decidedBy = 'arbiter:fail-closed';
    }

    return ArbiterOutcome(
      action: action,
      reasonCode: reasonCode,
      decidedBy: decidedBy,
      hostAllowed: hasConsent,
      isFailClosed: mustFailClosed,
      intent: intent,
    );
  }

  /// A zero/invalid overall confidence means there is no trustworthy
  /// classification. Non-zero thresholds remain unset pending the evaluation
  /// corpus (A36).
  static const double minimumClassificationConfidence = 0.5;

  /// The threshold above which a model intent counts as declared (A17.2).
  static const double _modelIntentThreshold = 0.8;

  static String _intentDecidedBy(GuardIntent intent, bool fromHost) {
    if (!fromHost) return 'arbiter:model-intent';
    switch (intent) {
      case GuardIntent.chat:
      case GuardIntent.report:
      case GuardIntent.code:
        return 'arbiter:host-intent';
      case GuardIntent.verify:
      case GuardIntent.other:
        return 'arbiter:host-intent';
    }
  }

  static GuardReason _reasonCodeFor(
    GuardAction action,
    List<Finding> findings,
  ) {
    switch (action) {
      case GuardAction.allow:
        return GuardReason.allowed;
      case GuardAction.block:
        return GuardReason.policyBlocked;
      case GuardAction.ask:
        return findings.any((finding) => finding.code == 'HEALTH')
            ? GuardReason.healthNeedsConfirmation
            : GuardReason.contextualNeedsIntent;
      case GuardAction.pseudonymize:
        return GuardReason.personalDataMasked;
      case GuardAction.redact:
        return GuardReason.redacted;
    }
  }
}
