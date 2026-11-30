import 'package:flutter_edge_ai/flutter_edge_ai.dart';

import '../classifier/classifier.dart';
import '../classifier/llm_classifier.dart';
import '../classifier/rules_only.dart';
import '../core/types.dart';
import 'guard_logic.dart';
import 'guard_service.dart';

/// Adapts the measured on-device guard model to the package's [Classifier]
/// seam, so the app and the reusable library share one policy engine.
///
/// [GuardService] asks the on-device model for a verdict on text the rules did
/// not block. The deterministic [RulesOnlyClassifier] contributes the
/// health/person/location spans that the model does not reliably locate.
///
/// Deterministic formal rules (card, credential, ID, phone, e-mail) run in
/// the egress pipeline and short-circuit before this classifier is ever
/// consulted, so there is no duplicate rules pass (A35).
///
/// When the model blocks with locatable `TAG: exact text` spans, those spans
/// are extracted and contributed as [Finding]s with [FindingSource.model].
///
/// This class lives in the app layer because it imports `flutter_edge_ai`; the
/// pure-Dart package only knows the [Classifier] interface.
class GuardModelClassifier implements Classifier {
  GuardModelClassifier({
    required this.chat,
    this.service = const GuardService(),
    this.fallback = const RulesOnlyClassifier(),
  });

  /// The session used for the model stage. It is owned by the caller.
  final InferenceChat chat;

  final GuardService service;

  /// The model-free classifier. It contributes the health/person/location
  /// spans that the model does not reliably locate. Formal rules are **not**
  /// re-run here: the egress pipeline already ran them (A35).
  final Classifier fallback;

  @override
  Future<Classification> classify(String text) async {
    // Soft findings only: health, person, location. Formal findings come from
    // the pipeline's EgressRules.
    final base = await fallback.classify(text);

    final decision = await service.evaluateModelOnly(
      transcript: text,
      chat: chat,
    );

    if (decision.decidedBy == 'model-error') {
      return Classification(
        tier: base.tier.mostSevere(GuardTier.t2),
        findings: base.findings,
        confidence: 0,
        isFailClosed: true,
        decidedBy: 'model-error',
      );
    }

    if (decision.decidedBy == 'model-uncertain') {
      return Classification(
        tier: base.tier.mostSevere(GuardTier.t2),
        findings: base.findings,
        confidence: 0.3,
        isFailClosed: true,
        decidedBy: 'model-uncertain',
      );
    }

    final rawReply = decision.rawReply;
    if (rawReply == null) {
      return Classification(
        tier: base.tier.mostSevere(GuardTier.t2),
        findings: base.findings,
        confidence: 0.5,
        isFailClosed: true,
        decidedBy: 'model-uncertain',
      );
    }

    // A stated SAFE is the model's own measured vocabulary ("SAFE", "The text
    // is SAFE."). Accept it: a SAFE answer never downgrades the rules.
    if (decision.verdict == GuardVerdict.safe) {
      return Classification(
        tier: base.tier,
        findings: base.findings,
        confidence: 0.6,
        isFailClosed: false,
        decidedBy: 'model',
      );
    }

    // The model blocked. Try to extract locatable TAG: exact text spans from
    // the raw reply (A34: last occurrence wins for repeated values).
    final parsed = LlmClassifier(generate: (_) async => rawReply)
        .parse(rawReply, text, base);

    // Only model-sourced findings are new; base findings are already soft.
    final modelFindings = parsed.findings
        .where((f) => f.source == FindingSource.model)
        .toList();

    final allFindings = <Finding>[...base.findings, ...modelFindings];

    return Classification(
      tier: parsed.tier.mostSevere(GuardTier.t2).mostSevere(base.tier),
      findings: allFindings,
      confidence: parsed.confidence,
      isFailClosed: parsed.isFailClosed,
      decidedBy: 'model',
    );
  }
}
