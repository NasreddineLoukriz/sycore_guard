import 'types.dart';

/// Optional context for a check.
///
/// It is metadata only: the guard does not use it to make a decision today.
/// It is accepted now so a future signed policy can scope rules per
/// project/tenant without changing the public API.
class GuardContext {
  const GuardContext({this.projectId, this.userId, this.locale});

  final String? projectId;
  final String? userId;
  final String? locale;
}

/// The outcome of one guard check.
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

  /// Why this action was chosen. Never contains a raw secret value.
  final String reason;

  /// `rules`, `model`, `model-uncertain`, `model-error`, `classifier-error`.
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
      'decidedBy: $decidedBy, findings: ${findings.length})';
}
