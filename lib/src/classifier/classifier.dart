import '../core/types.dart';

/// What a classifier reports: the tier it believes the text belongs to, plus
/// the spans it can locate.
///
/// The classifier never chooses an action. It reports a tier and the policy
/// turns that into `allow` / `ask` / `pseudonymize` / `block` (D6/D7).
class Classification {
  const Classification({
    required this.tier,
    this.findings = const <Finding>[],
    this.confidence = 1.0,
    this.isFailClosed = false,
    this.decidedBy = 'rules',
    this.intent,
    this.intentConfidence = 0.0,
  });

  /// Nothing sensitive was found.
  static const Classification clean = Classification(tier: GuardTier.t4);

  final GuardTier tier;
  final List<Finding> findings;

  /// 0..1. The policy may lower this into a stricter tier later.
  final double confidence;

  /// True when the classifier could not answer and the tier is the fail-closed
  /// minimum (D16), not a positive detection.
  final bool isFailClosed;

  /// `rules`, `model`, `model-uncertain`, `model-error`.
  final String decidedBy;

  /// The intent the classifier inferred in the same structured call (A9/A39).
  ///
  /// `null` when the classifier did not infer one. A host-declared
  /// [GuardContext.intent] always wins over this value.
  final GuardIntent? intent;

  /// The classifier's confidence in [intent], 0..1. The arbiter only treats a
  /// model intent as declared at or above its threshold (A17.2).
  final double intentConfidence;

  bool get hasFindings => findings.isNotEmpty;

  bool get hasSelfHarm => findings.any((f) => f.code == 'SELF_HARM');
}

/// The egress classifier seam.
///
/// The default implementation is [RulesOnlyClassifier]; [LlmClassifier] wraps a
/// model behind the same interface, so a host can upgrade without changing the
/// pipeline. NER is a future implementation of this interface, not an API
/// change.
abstract interface class Classifier {
  Future<Classification> classify(String text);
}

/// The verdict of an ingress classifier.
class IngressClassification {
  const IngressClassification({
    this.isUnsafe = false,
    this.reason,
    this.findings = const <Finding>[],
    this.confidence = 1.0,
    this.isFailClosed = false,
  });

  /// The reply passed every classifier check.
  static const IngressClassification safe = IngressClassification();

  final bool isUnsafe;

  /// Safe to show to a person; never contains the raw reply.
  final String? reason;

  final List<Finding> findings;
  final double confidence;
  final bool isFailClosed;
}

/// The ingress classifier seam (harmful content, jailbreak, unsafe advice).
///
/// The deterministic sanitizers run before this and do not depend on it: the
/// package keeps working with [RulesOnlyIngressClassifier] and no model (D18).
abstract interface class IngressClassifier {
  Future<IngressClassification> classify(String text);
}
