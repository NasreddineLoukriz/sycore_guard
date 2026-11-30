import 'types.dart';

/// Optional context for a check.
///
/// It is metadata plus decision inputs:
///
/// * [intent] is per-call (A3): the host passes it with every `check`. It
///   never lives on the guard object.
/// * [consent] closes the ask→approve→send loop (A23): after an `ask` decision
///   and user approval, the host retries the same check with a consent, and the
///   arbiter may turn the action into `allow`.
class GuardContext {
  const GuardContext({
    this.projectId,
    this.userId,
    this.locale,
    this.intent,
    this.consent,
  });

  final String? projectId;
  final String? userId;
  final String? locale;

  /// What the user is trying to do with this message, declared by the host.
  /// Per call; never a guard-level property (A3). The LLM may also infer it
  /// in the same structured call (A9/A39).
  final GuardIntent? intent;

  /// User consent given after an `ask`, so the same check can be retried and
  /// closed (A23). Null means no consent has been granted yet.
  final Consent? consent;

  /// Returns a copy with [intent] set (host-declared intent).
  GuardContext withIntent(GuardIntent intent) => GuardContext(
    projectId: projectId,
    userId: userId,
    locale: locale,
    intent: intent,
    consent: consent,
  );

  /// Returns a copy with [consent] set (user approved an `ask`).
  GuardContext withConsent(Consent consent) => GuardContext(
    projectId: projectId,
    userId: userId,
    locale: locale,
    intent: intent,
    consent: consent,
  );
}

/// The outcome of one guard check.
///
/// `reason` is English diagnostics only. The machine-readable decision lives in
/// [reasonCode] (A2/A14).
class GuardDecision {
  const GuardDecision({
    required this.direction,
    required this.action,
    required this.transformedText,
    required this.reason,
    required this.decidedBy,
    this.findings = const <Finding>[],
    this.maskingMap = const MaskingMap.empty(),
    this.isFailClosed = false,
    this.supportResources = false,
    this.reasonCode = GuardReason.none,
    this.intent,
    this.hostAllowed = false,
  });

  final GuardDirection direction;
  final GuardAction action;

  /// What the host should send (egress) or show (ingress).
  ///
  /// * [GuardAction.allow]: the text, with token-injection characters escaped.
  /// * [GuardAction.pseudonymize] / [GuardAction.ask]: masked text carrying
  ///   `[PERSON_1]`-style tokens. The original values are in [maskingMap].
  /// * [GuardAction.redact] / [GuardAction.block]: an irreversible preview with
  ///   the values replaced by `X` runs or tokens, safe to show.
  final String transformedText;

  /// Why this action was chosen. English diagnostics only; never contains a
  /// raw secret value (A2).
  final String reason;

  /// `rules`, `model`, `model-uncertain`, `model-error`, `classifier-error`,
  /// `arbiter:host-intent`, `arbiter:llm-intent`, `arbiter:cue`, `verifier`.
  final String decidedBy;

  final List<Finding> findings;

  /// Present for `pseudonymize` and `ask` on the egress path. Empty on block
  /// and on ingress (D10/D24).
  final MaskingMap maskingMap;

  /// True when the decision was forced by a failure (model error, timeout,
  /// low confidence) rather than by the content. The action is then at least
  /// the fail-closed tier's action (D16).
  final bool isFailClosed;

  /// True when a self-harm signal was found: the text is allowed through and
  /// the host should show local support resources (D13).
  final bool supportResources;

  /// The machine-readable reason for this decision (A2/A14). The host renders
  /// its own localised message from this code; [reason] is diagnostics only.
  final GuardReason reasonCode;

  /// The intent used for this decision, whether declared by the host or
  /// inferred by the model (A9/A14).
  final GuardIntent? intent;

  /// True when the host declared (via consent) that the contextual values may
  /// be sent unmasked (A23).
  final bool hostAllowed;

  bool get isBlocked => action == GuardAction.block;
  bool get isAllowed => action == GuardAction.allow;
  bool get needsConfirmation => action == GuardAction.ask;
  bool get wasPseudonymized => action == GuardAction.pseudonymize;

  bool get hasFindings => findings.isNotEmpty;

  bool get canBeSent =>
      action == GuardAction.allow ||
      action == GuardAction.pseudonymize ||
      action == GuardAction.redact;

  @override
  String toString() =>
      'GuardDecision(${direction.name}, ${action.name}, '
      'decidedBy: $decidedBy, reasonCode: $reasonCode, '
      'findings: ${findings.length})';
}
