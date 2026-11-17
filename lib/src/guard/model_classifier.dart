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
/// [GuardService] asks the shipped 0.6B model for structured `TAG: exact text`
/// lines. The adapter validates those values against the original input before
/// adding spans; an unlocatable finding remains fail-closed. Deterministic
/// rules still run first and keep their span-level findings.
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
  /// spans that the model does not reliably locate.
  final Classifier fallback;

  @override
  Future<Classification> classify(String text) async {
    final base = await fallback.classify(text);
    final decision = await service.evaluate(transcript: text, chat: chat);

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

    final parsed = LlmClassifier(
      generate: (_) async => rawReply,
    ).parse(rawReply, text, base);

    // A stated SAFE is the model's own measured vocabulary ("SAFE", "The text
    // is SAFE."). Accept it and keep the deterministic findings: a SAFE answer
    // never downgrades the rules.
    if (decision.verdict == GuardVerdict.safe) {
      return Classification(
        tier: base.tier,
        findings: base.findings,
        confidence: 0.6,
        isFailClosed: false,
        decidedBy: 'model',
      );
    }

    // The model blocked. Located spans are a bonus (they let the policy mask
    // instead of ask); without them the verdict stays fail-closed, but it is
    // still a model verdict, not a model failure.
    return Classification(
      tier: parsed.tier.mostSevere(GuardTier.t2),
      findings: parsed.findings,
      confidence: parsed.confidence,
      isFailClosed: parsed.isFailClosed,
      decidedBy: 'model',
    );
  }
}
