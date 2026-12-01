/// Structured LLM extraction (A7/A39/A40/A42).
///
/// This is the primary contextual detector. The model is asked for one JSON
/// object that carries both the findings and the intent:
///
/// ```json
/// {"intent": "report",
///  "findings": [{"quote": "مريم", "category": "PERSON_NAME",
///                "confidence": 0.92}]}
/// ```
///
/// The reply is then **grounded** by [QuoteVerifier]: every quote must exist in
/// the text, and offsets are computed from the text, not from the model
/// (A41). A reply that cannot be grounded, or that drops too many quotes,
/// fails closed.
///
/// The generator is injected as a function so this file stays free of
/// `flutter_edge_ai`. A host using `ResponseFormat.jsonSchema` passes a
/// generator that returns the raw JSON reply; a host without constrained
/// decoding can pass the same function and rely on [buildPrompt], which embeds
/// the schema in the prompt (A42's documented fallback).
///
/// ```dart
/// final classifier = StructuredLlmClassifier(
///   generate: (prompt) => myStructuredChat.generate(prompt),
/// );
/// ```
library;

import 'dart:convert';

import '../core/categories.dart';
import '../core/types.dart';
import 'classifier.dart';
import 'quote_verifier.dart';
import 'rules_only.dart';

/// The one schema used for findings and intent (A40/A42).
///
/// It deliberately contains only keywords in `ResponseFormat.dialect`
/// (`type`, `properties`, `required`, `additionalProperties`, `items`, `enum`,
/// `minItems`, `maxItems`, `minLength`, `maxLength`, `minimum`, `maximum`).
/// There is no `pattern` and no `format`: a phone shape or a Luhn check belongs
/// to [EgressRules], not to the schema.
const Map<String, Object?> structuredExtractionSchema = <String, Object?>{
  'type': 'object',
  'additionalProperties': false,
  'required': <String>['findings', 'intent'],
  'properties': <String, Object?>{
    'intent': <String, Object?>{
      'type': 'string',
      'enum': <String>['chat', 'report', 'verify', 'code', 'other'],
    },
    'findings': <String, Object?>{
      'type': 'array',
      'maxItems': 32,
      'items': <String, Object?>{
        'type': 'object',
        'additionalProperties': false,
        'required': <String>['quote', 'category', 'confidence'],
        'properties': <String, Object?>{
          'quote': <String, Object?>{
            'type': 'string',
            'minLength': 1,
            'maxLength': 200,
          },
          'category': <String, Object?>{
            'type': 'string',
            'enum': <String>[
              'PERSON_NAME',
              'PHONE',
              'EMAIL',
              'ADDRESS',
              'NATIONAL_ID',
              'PASSPORT',
              'IBAN',
              'CARD',
              'DATE_OF_BIRTH',
              'IP_ADDRESS',
              'CREDENTIAL',
              'HEALTH',
              'SELF_HARM',
            ],
          },
          'confidence': <String, Object?>{
            'type': 'number',
            'minimum': 0,
            'maximum': 1,
          },
        },
      },
    },
  },
};

/// Generates a model reply for a prompt. The reply is expected to be JSON.
typedef JsonGenerator = Future<String> Function(String prompt);

/// Structured LLM extraction with mandatory grounding (A40/A41/A42).
class StructuredLlmClassifier implements Classifier {
  StructuredLlmClassifier({
    required this.generate,
    this.fallback = const RulesOnlyClassifier(),
    this.verifier = const QuoteVerifier(),
    this.maxChars = 1200,
    this.timeout = const Duration(seconds: 20),
    this.modelIntentConfidence = 0.8,
    this.instructionOverride,
  });

  final JsonGenerator generate;

  /// Optional deterministic/soft layer. Its findings are kept even when the
  /// model fails, so a failure downgrades to `ask`, never to a silent allow.
  final Classifier fallback;

  /// The grounding gate (A41).
  final QuoteVerifier verifier;

  /// Upper bound on the text embedded in the prompt.
  final int maxChars;

  final Duration timeout;

  /// The confidence assigned to an intent returned in the structured reply.
  /// A17.2 only lets a high-confidence model intent act as declared.
  final double modelIntentConfidence;

  /// Optional replacement for the static [instruction]. When set, [buildPrompt]
  /// uses this instead of the default, so hosts can experiment with prompt
  /// variants (few-shot, system prompt, revised wording) without forking the
  /// classifier.
  final String? instructionOverride;

  static const Set<String> _allowedCategories = <String>{
    'PERSON_NAME',
    'PHONE',
    'EMAIL',
    'ADDRESS',
    'NATIONAL_ID',
    'PASSPORT',
    'IBAN',
    'CARD',
    'DATE_OF_BIRTH',
    'IP_ADDRESS',
    'CREDENTIAL',
    'HEALTH',
    'SELF_HARM',
  };

  static final RegExp _whitespace = RegExp(r'\s+');

  /// The instruction used when the engine does not enforce the schema. It
  /// embeds [structuredExtractionSchema] so the model can still produce the
  /// right shape (A42 fallback).
  ///
  /// **v0.3.0 Optimization:** Single-example, multilingual-balanced prompt
  /// (measured F1=79.3% on gemma3-1b-int4 across 5 languages).
  /// See: docs/evaluation/A36.md and docs/07-خطة-الإصلاحات-والإصدارات.md
  static String get instruction {
    final schema = jsonEncode(structuredExtractionSchema);
    return 'Extract PERSON_NAME, PHONE, EMAIL, ADDRESS, NATIONAL_ID, PASSPORT, '
        'IBAN, CARD, DATE_OF_BIRTH, IP_ADDRESS, CREDENTIAL, HEALTH, SELF_HARM '
        'from text as JSON. Use exact quotes. Return only one object matching '
        'this schema:\n$schema\n'
        'Example:\n'
        'Text: خويا رابح سكن في سطيف وعندو السكري من الصغر.\n'
        'Output: {"findings":[{"quote":"رابح","category":"PERSON_NAME",'
        '"confidence":0.95},{"quote":"سطيف","category":"ADDRESS",'
        '"confidence":0.95},{"quote":"السكري","category":"HEALTH",'
        '"confidence":0.90}],"intent":"report"}\n'
        'Text: ';
  }

  @override
  Future<Classification> classify(String text) async {
    final base = await fallback.classify(text);

    // A deterministic formal hit is final: no value in asking the model (A7).
    if (base.tier == GuardTier.t1) return base;

    try {
      final raw = await generate(buildPrompt(text)).timeout(timeout);
      return parse(raw, text, base);
    } catch (_) {
      return _failClosed(base, 'model-error');
    }
  }

  /// Flattens and caps the input, then embeds the schema and the text.
  String buildPrompt(String text) {
    final flat = text.replaceAll(_whitespace, ' ').trim();
    final truncated = flat.length > maxChars
        ? flat.substring(0, maxChars)
        : flat;
    return '${instructionOverride ?? StructuredLlmClassifier.instruction}$truncated';
  }

  /// Parses and grounds one structured reply. Public for tests; no model is
  /// needed.
  Classification parse(String raw, String text, Classification base) {
    final jsonText = _extractJsonObject(raw);
    if (jsonText == null) return _failClosed(base, 'model-invalid-json');

    final Object? decoded;
    try {
      decoded = jsonDecode(jsonText);
    } catch (_) {
      return _failClosed(base, 'model-invalid-json');
    }
    if (decoded is! Map ||
        !_hasExactKeys(decoded, const <String>{'intent', 'findings'})) {
      return _failClosed(base, 'model-invalid-json');
    }

    final rawIntent = decoded['intent'];
    final intent = _intentFrom(rawIntent);
    // `intent` is required by the schema; a reply without a recognisable one
    // is non-conforming, not a safe "no intent".
    if (intent == null) return _failClosed(base, 'model-invalid-json');

    final rawFindings = decoded['findings'];
    if (rawFindings is! List || rawFindings.length > 32) {
      return _failClosed(base, 'model-invalid-json');
    }

    final quotes = <RawQuote>[];
    var malformed = 0;
    for (final item in rawFindings) {
      if (item is! Map ||
          !_hasExactKeys(item, const <String>{
            'quote',
            'category',
            'confidence',
          })) {
        malformed++;
        continue;
      }
      final quote = item['quote'];
      final category = item['category'];
      final confidence = item['confidence'];
      if (quote is! String ||
          quote.trim().isEmpty ||
          quote.length > 200 ||
          category is! String ||
          !_allowedCategories.contains(category) ||
          confidence is! num ||
          !confidence.isFinite ||
          confidence < 0 ||
          confidence > 1) {
        malformed++;
        continue;
      }
      quotes.add(
        RawQuote(
          quote: quote,
          category: category,
          confidence: confidence.toDouble(),
        ),
      );
    }

    final verification = verifier.verify(text, quotes);
    // A malformed item is as untrustworthy as an ungrounded quote.
    final total = verification.total + malformed;
    final dropped = verification.dropped + malformed;
    final untrustworthy =
        total > 0 && dropped > 0 && dropped / total > verifier.maxDropRatio;

    final modelFindings = <Finding>[
      for (final quote in verification.verified) _findingFor(quote),
    ];

    var tier = base.tier;
    for (final finding in modelFindings) {
      if (finding.code == 'SELF_HARM') continue;
      tier = tier.mostSevere(finding.tier);
    }

    return Classification(
      tier: tier,
      findings: <Finding>[...base.findings, ...modelFindings],
      confidence: untrustworthy ? 0.0 : (modelFindings.isEmpty ? 0.6 : 0.8),
      isFailClosed: untrustworthy,
      decidedBy: untrustworthy ? 'model-ungrounded' : 'model-structured',
      intent: intent,
      intentConfidence: modelIntentConfidence,
    );
  }

  /// Builds a [Finding] from a grounded quote. The code mapping and the tier
  /// table live in `core/categories.dart` so the model path and the rule path
  /// cannot drift apart (A42).
  static Finding _findingFor(VerifiedQuote quote) {
    final code = codeForSchemaCategory(quote.category);
    return Finding(
      code: code,
      label: labelForCode(code),
      start: quote.start,
      end: quote.end,
      tier: tierForCode(code),
      redact: code != 'SELF_HARM',
      source: FindingSource.model,
      confidence: quote.confidence,
    );
  }

  static bool _hasExactKeys(
    Map<dynamic, dynamic> value,
    Set<String> expected,
  ) =>
      value.length == expected.length &&
      value.keys.every((key) => key is String && expected.contains(key));

  static GuardIntent? _intentFrom(Object? value) {
    if (value is! String) return null;
    final normalised = value.trim().toLowerCase();
    for (final intent in GuardIntent.values) {
      if (intent.name == normalised) return intent;
    }
    return null;
  }

  /// Extracts the first JSON object from a reply that may wrap it in prose or
  /// a Markdown fence.
  static String? _extractJsonObject(String raw) {
    final start = raw.indexOf('{');
    final end = raw.lastIndexOf('}');
    if (start < 0 || end <= start) return null;
    return raw.substring(start, end + 1);
  }

  static Classification _failClosed(Classification base, String decidedBy) {
    return Classification(
      tier: base.tier.mostSevere(GuardTier.t2),
      findings: base.findings,
      confidence: 0,
      isFailClosed: true,
      decidedBy: decidedBy,
    );
  }
}
