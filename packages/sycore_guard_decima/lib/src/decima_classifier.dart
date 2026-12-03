/// The opt-in classifier: Decima PII spans, behind the package's seam.
library;

import 'package:sycore_guard/sycore_guard.dart';

import 'span_decoder.dart';

/// Anything that can turn text into model spans.
///
/// [DecimaModel] is the real implementation. Tests use a fake so the mapping
/// and fail-open behaviour are checked without ONNX.
abstract interface class SpanExtractor {
  /// Finds PII spans in [text].
  Future<List<ModelSpan>> extract(String text);

  /// False while the model is loading or after a permanent load failure.
  bool get isReady;
}

/// Turns Decima spans into [Finding]s that the arbiter already understands.
///
/// The model is **advisory** (A19/A43): every finding is emitted with
/// [FindingSource.model], so the arbiter caps an unconfirmed detection at
/// `ask` and a formal rule still wins on the same span. The classifier never
/// picks an action.
class DecimaClassifier implements Classifier {
  DecimaClassifier(this.extractor, {this.confidence = 0.8});

  /// The model behind the classifier.
  final SpanExtractor extractor;

  /// Reported confidence for a model span. The measured token F1 is 0.9935,
  /// but this is a detector confidence, not a calibrated probability.
  final double confidence;

  @override
  Future<Classification> classify(String text) async {
    if (text.trim().isEmpty) return Classification.clean;

    // Not ready is normal: the host may check a message while the model warms
    // up in the background. Rules-only behaviour is the correct answer then,
    // and it must never block (A43).
    if (!extractor.isReady) {
      return const Classification(
        tier: GuardTier.t4,
        decidedBy: 'model-unavailable',
      );
    }

    List<ModelSpan> spans;
    try {
      spans = await extractor.extract(text);
    } on Object {
      // A model failure must not turn a safe message into a block. The
      // deterministic rules already ran; return clean and say why.
      return const Classification(
        tier: GuardTier.t4,
        decidedBy: 'model-error',
      );
    }
    if (spans.isEmpty) {
      return const Classification(tier: GuardTier.t4, decidedBy: 'model');
    }

    final findings = <Finding>[];
    for (final span in spans) {
      final code = codeForSchemaCategory(span.label);
      if (code == 'SENSITIVE') continue;
      findings.add(
        Finding(
          code: code,
          label: labelForCode(code),
          start: span.start,
          end: span.end,
          tier: tierForCode(code),
          maskedSample: _maskedSample(span.text),
          source: FindingSource.model,
          confidence: confidence,
        ),
      );
    }
    if (findings.isEmpty) {
      return const Classification(tier: GuardTier.t4, decidedBy: 'model');
    }

    final rank = findings
        .map((finding) => finding.tier.rank)
        .reduce((a, b) => a < b ? a : b);
    return Classification(
      tier: GuardTier.values[rank - 1],
      findings: findings,
      confidence: confidence,
      decidedBy: 'model',
    );
  }

  static String _maskedSample(String value) {
    if (value.isEmpty) return '';
    final first = String.fromCharCode(value.runes.first);
    return '$first•••';
  }
}
