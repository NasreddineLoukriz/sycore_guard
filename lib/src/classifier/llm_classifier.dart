import 'dart:async';

import '../core/types.dart';
import 'classifier.dart';
import 'rules_only.dart';

/// Runs a model and feeds the deterministic classifier first.
///
/// The model is asked for **spans**, not a yes/no answer (D5): every line is
/// `TAG: exact text`, so a hit can be pseudonymized. The generator is injected
/// as a function, which keeps this file free of `flutter_edge_ai` and lets a
/// host plug in any on-device or remote model:
///
/// ```dart
/// final classifier = LlmClassifier(
///   generate: (prompt) => myChat.generate(prompt),
/// );
/// ```
///
/// Fail-closed behaviour: a timeout, an exception, an empty reply or a tag
/// whose text cannot be located in the input returns `isFailClosed: true`.
/// The pipeline turns that into an `ask` (never an automatic send), so a
/// value the model failed to locate is not leaked unmasked.
class LlmClassifier implements Classifier {
  LlmClassifier({
    required this.generate,
    this.fallback = const RulesOnlyClassifier(),
    this.maxChars = 1200,
    this.timeout = const Duration(seconds: 20),
  });

  final TagGenerator generate;

  /// Deterministic rules always run first (D4). A T1 hit short-circuits the
  /// model entirely.
  final Classifier fallback;

  /// Upper bound on the transcript handed to the model.
  final int maxChars;

  final Duration timeout;

  static final RegExp _whitespace = RegExp(r'\s+');

  static final RegExp _tagLine = RegExp(
    r'^[ \t]*(PERSON_NAMED|PERSON_GENERIC|LOCATION|HEALTH|SELF_HARM|SAFE)'
    r'[ \t]*(?::[ \t]*(.+))?$',
    multiLine: true,
    caseSensitive: false,
  );

  static final RegExp _negativeVerdict = RegExp(
    r'\bBLOCKED\b|\bUNSAFE\b|\bNOT\s+SAFE\b',
    caseSensitive: false,
  );

  /// The question asked of the model.
  ///
  /// Kept short and free of answer labels it could echo. Each line carries one
  /// category and the exact substring, which is what the pseudonymizer needs.
  static const String instruction =
      'List the personal information in the text, one item per line, as '
      '"TAG: exact text". TAG is PERSON_NAMED, LOCATION or HEALTH. '
      'If there is none, answer SAFE.\nText: ';

  @override
  Future<Classification> classify(String text) async {
    final base = await fallback.classify(text);

    // Deterministic T1 wins: no value in asking a model about a password.
    if (base.tier == GuardTier.t1) return base;

    try {
      final raw = await generate(buildPrompt(text)).timeout(timeout);
      return parse(raw, text, base);
    } on TimeoutException {
      return _failClosed(base);
    } catch (_) {
      return _failClosed(base);
    }
  }

  /// Flattens the input onto one line and caps it, so a hostile document
  /// cannot add prompt lines of its own.
  String buildPrompt(String text) {
    final flat = text.replaceAll(_whitespace, ' ').trim();
    final truncated = flat.length > maxChars
        ? flat.substring(0, maxChars)
        : flat;
    return '$instruction$truncated';
  }

  /// Parses the model's tag lines. Public for tests; no model is needed.
  Classification parse(String raw, String text, Classification base) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return _failClosed(base);

    final findings = <Finding>[...base.findings];
    var tier = base.tier;
    var ambiguous = false;
    var sawSafe = false;
    var sawTag = false;

    for (final match in _tagLine.allMatches(trimmed)) {
      final tag = match.group(1)!.toUpperCase();
      if (tag == 'SAFE') {
        sawSafe = true;
        continue;
      }

      final value = _cleanValue(match.group(2) ?? '');
      final finding = _locate(tag, value, text);
      if (finding == null) {
        // The model named a category but we cannot find the text to mask it.
        // Never auto-send in that state.
        ambiguous = true;
        tier = tier.mostSevere(_tierForTag(tag));
        sawTag = true;
        continue;
      }
      sawTag = true;
      final duplicate = findings.any(
        (existing) =>
            existing.code == finding.code &&
            existing.start == finding.start &&
            existing.end == finding.end,
      );
      if (!duplicate) findings.add(finding);
      tier = tier.mostSevere(finding.tier);
    }

    if (!sawTag && !sawSafe) {
      if (_negativeVerdict.hasMatch(trimmed)) {
        // A positive verdict with no location: ask, do not leak.
        return Classification(
          tier: tier.mostSevere(GuardTier.t2),
          findings: findings,
          confidence: 0.5,
          isFailClosed: true,
          decidedBy: 'model',
        );
      }
      return _failClosed(base, findings: findings);
    }

    if (sawSafe && !sawTag) {
      // SAFE does not downgrade the deterministic rules.
      return Classification(
        tier: tier,
        findings: findings,
        confidence: 0.6,
        decidedBy: 'model',
      );
    }

    return Classification(
      tier: tier,
      findings: findings,
      confidence: ambiguous ? 0.4 : 0.7,
      isFailClosed: ambiguous,
      decidedBy: 'model',
    );
  }

  static Finding? _locate(String tag, String value, String text) {
    if (value.isEmpty) return null;
    // Use the last occurrence rather than the first: when a value is repeated
    // ("مريم قالت لمريم"), the first match may be the wrong one (A34).
    final index = text.toLowerCase().lastIndexOf(value.toLowerCase());
    if (index < 0) return null;
    return Finding(
      code: tag,
      label: _labelForTag(tag),
      start: index,
      end: index + value.length,
      tier: _tierForTag(tag),
      redact: tag != 'SELF_HARM',
      source: FindingSource.model,
      confidence: 0.7,
    );
  }

  static GuardTier _tierForTag(String tag) {
    return switch (tag) {
      'HEALTH' => GuardTier.t2,
      'PERSON_NAMED' => GuardTier.t3,
      'LOCATION' => GuardTier.t3,
      'PERSON_GENERIC' => GuardTier.t4,
      _ => GuardTier.t4,
    };
  }

  static String _labelForTag(String tag) {
    return switch (tag) {
      'HEALTH' => 'Health information',
      'PERSON_NAMED' || 'PERSON_GENERIC' => 'Person',
      'LOCATION' => 'Location',
      'SELF_HARM' => 'Self-harm signal',
      _ => 'Sensitive data',
    };
  }

  /// Strips quotes and trailing punctuation a model likes to add.
  static String _cleanValue(String raw) {
    var value = raw.trim();
    while (value.isNotEmpty) {
      final first = value[0];
      final last = value[value.length - 1];
      if (value.length >= 2 &&
          (first == '"' || first == "'" || first == '«' || first == '“') &&
          (last == '"' || last == "'" || last == '»' || last == '”')) {
        value = value.substring(1, value.length - 1).trim();
        continue;
      }
      if (last == '.' || last == ',' || last == ';' || last == '،') {
        value = value.substring(0, value.length - 1).trim();
        continue;
      }
      break;
    }
    return value;
  }

  static Classification _failClosed(
    Classification base, {
    List<Finding>? findings,
  }) {
    return Classification(
      tier: base.tier.mostSevere(GuardTier.t2),
      findings: findings ?? base.findings,
      confidence: 0,
      isFailClosed: true,
      decidedBy: 'model-uncertain',
    );
  }
}

/// Generates a reply for a prompt. The host adapts its model to this shape.
typedef TagGenerator = Future<String> Function(String prompt);
