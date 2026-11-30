import 'dart:convert';
import 'dart:io';

import 'package:sycore_guard/sycore_guard.dart';

/// One gold finding in an A36 corpus case.
class A36Expected {
  const A36Expected({
    required this.source,
    required this.code,
    required this.quote,
  });

  final FindingSource source;
  final String code;
  final String quote;
}

/// One curated utterance in the A36 evaluation corpus.
class A36Case {
  const A36Case({
    required this.id,
    required this.locale,
    required this.text,
    this.expected = const <A36Expected>[],
  });

  final String id;
  final String locale;
  final String text;
  final List<A36Expected> expected;

  factory A36Case.fromJson(Map<String, Object?> json) {
    final expectedJson = json['expected'];
    if (expectedJson is! List) {
      throw FormatException('Missing expected[] in ${json['id']}');
    }
    final text = json['text']! as String;
    final expected = <A36Expected>[];
    for (final item in expectedJson) {
      if (item is! Map) {
        throw FormatException('Malformed gold finding in ${json['id']}');
      }
      final sourceName = item['source'] as String?;
      final source = sourceName == null
          ? null
          : FindingSource.values.byName(sourceName);
      final code = item['code'] as String?;
      final quote = item['quote'] as String?;
      if ((source != FindingSource.formal &&
              source != FindingSource.soft &&
              source != FindingSource.model) ||
          code == null ||
          quote == null ||
          quote.isEmpty ||
          !text.contains(quote)) {
        throw FormatException('Invalid gold span in ${json['id']}');
      }
      expected.add(A36Expected(source: source!, code: code, quote: quote));
    }

    return A36Case(
      id: json['id']! as String,
      locale: json['locale']! as String,
      text: text,
      expected: List<A36Expected>.unmodifiable(expected),
    );
  }
}

/// Loads newline-delimited JSON cases.
List<A36Case> loadA36Corpus(File file) => file
    .readAsLinesSync()
    .where((line) => line.trim().isNotEmpty && !line.trimLeft().startsWith('#'))
    .map((line) => A36Case.fromJson(jsonDecode(line) as Map<String, Object?>))
    .toList(growable: false);

/// Counted span-level metrics for one source/category pair.
class A36Metric {
  int truePositive = 0;
  int falsePositive = 0;
  int falseNegative = 0;

  double? get precision => _ratio(truePositive, truePositive + falsePositive);
  double? get recall => _ratio(truePositive, truePositive + falseNegative);

  double? get f1 {
    final p = precision;
    final r = recall;
    if (p == null || r == null || p + r == 0) return null;
    return 2 * p * r / (p + r);
  }

  void add({required int tp, required int fp, required int fn}) {
    truePositive += tp;
    falsePositive += fp;
    falseNegative += fn;
  }

  static double? _ratio(int numerator, int denominator) =>
      denominator == 0 ? null : numerator / denominator;
}

/// Evaluation output. Keys are stable source/category strings such as
/// `formal/CONTACT`, `soft/HEALTH`, or `model/PERSON_NAMED`.
class A36Report {
  A36Report({
    required this.caseCount,
    required this.metrics,
    required this.mismatches,
  });

  final int caseCount;
  final Map<String, A36Metric> metrics;
  final List<String> mismatches;

  String toMarkdown() {
    final out = StringBuffer()
      ..writeln('| Source/category | TP | FP | FN | Precision | Recall | F1 |')
      ..writeln('|---|---:|---:|---:|---:|---:|---:|');
    for (final entry
        in metrics.entries.toList()..sort((a, b) => a.key.compareTo(b.key))) {
      final metric = entry.value;
      out.writeln(
        '| ${entry.key} | ${metric.truePositive} | ${metric.falsePositive} | '
        '${metric.falseNegative} | ${_percent(metric.precision)} | '
        '${_percent(metric.recall)} | ${_percent(metric.f1)} |',
      );
    }
    if (mismatches.isNotEmpty) {
      out
        ..writeln()
        ..writeln('### Span-level errors')
        ..writeln()
        ..writeln(
          '| Case | Source/category | Gold span(s) | Detected span(s) |',
        )
        ..writeln('|---|---|---|---|');
      for (final mismatch in mismatches) {
        out.writeln(mismatch);
      }
    }
    return out.toString();
  }

  static String _percent(double? value) =>
      value == null ? '—' : '${(value * 100).toStringAsFixed(1)}%';
}

/// Deterministic, exact-span evaluation for formal, soft, and optional model
/// sources (A36). It scores actionable findings only; T4 non-redacting cues do
/// not count as leaks or false positives.
class A36Evaluator {
  const A36Evaluator({this.formalRules = const EgressRules()});

  final EgressRules formalRules;

  Future<A36Report> evaluate(
    List<A36Case> cases, {
    Classifier softClassifier = const RulesOnlyClassifier(),
    Classifier? modelClassifier,
  }) async {
    final metrics = <String, A36Metric>{};
    final mismatches = <String>[];

    for (final example in cases) {
      final formal = formalRules.detectFormal(example.text);
      final softClass = await softClassifier.classify(example.text);
      final soft = softClass.findings
          .where((finding) => finding.source == FindingSource.soft)
          .toList(growable: false);
      final model =
          modelClassifier == null ||
              formal.any((finding) => isInvariant(finding.code))
          ? const <Finding>[]
          : (await modelClassifier.classify(example.text)).findings
                .where((finding) => finding.source == FindingSource.model)
                .toList(growable: false);

      _score(metrics, mismatches, example, FindingSource.formal, formal);
      _score(metrics, mismatches, example, FindingSource.soft, soft);
      if (modelClassifier != null) {
        _score(metrics, mismatches, example, FindingSource.model, model);
      }
    }

    return A36Report(
      caseCount: cases.length,
      metrics: metrics,
      mismatches: List<String>.unmodifiable(mismatches),
    );
  }

  static void _score(
    Map<String, A36Metric> allMetrics,
    List<String> mismatches,
    A36Case example,
    FindingSource source,
    List<Finding> detected,
  ) {
    final expected = <String>{};
    final expectedCodes = <String>{};
    for (final item in example.expected.where(
      (gold) => gold.source == source,
    )) {
      expectedCodes.add(item.code);
      for (final start in _allOccurrences(example.text, item.quote)) {
        expected.add(_spanKey(item.code, start, start + item.quote.length));
      }
    }

    final actual = <String>{};
    final actualCodes = <String>{};
    for (final finding in detected) {
      if (!finding.redact ||
          finding.tier == GuardTier.t4 ||
          finding.code == 'SELF_HARM') {
        continue;
      }
      actual.add(_spanKey(finding.code, finding.start, finding.end));
      actualCodes.add(finding.code);
    }

    final codes = <String>{...actualCodes, ...expectedCodes};
    for (final code in codes) {
      final expectedForCode = expected
          .where((key) => key.startsWith('$code\u0000'))
          .toSet();
      final actualForCode = actual
          .where((key) => key.startsWith('$code\u0000'))
          .toSet();
      final metric = allMetrics.putIfAbsent(
        '${source.name}/$code',
        A36Metric.new,
      );
      final tp = expectedForCode.intersection(actualForCode).length;
      final fp = actualForCode.difference(expectedForCode).length;
      final fn = expectedForCode.difference(actualForCode).length;
      metric.add(tp: tp, fp: fp, fn: fn);
      if (fp > 0 || fn > 0) {
        mismatches.add(
          '| ${example.id} | ${source.name}/$code | '
          '${_displaySpans(expectedForCode, example.text)} | '
          '${_displaySpans(actualForCode, example.text)} |',
        );
      }
    }
  }

  static String _displaySpans(Set<String> keys, String text) {
    if (keys.isEmpty) return '—';
    final spans = keys.map((key) {
      final parts = key.split('\u0000');
      final start = int.parse(parts[1]);
      final end = int.parse(parts[2]);
      return '`${text.substring(start, end)}`@$start:$end';
    }).toList()..sort();
    return spans.join(', ');
  }

  static Iterable<int> _allOccurrences(String text, String quote) sync* {
    if (quote.isEmpty) return;
    var from = 0;
    while (from <= text.length - quote.length) {
      final index = text.indexOf(quote, from);
      if (index < 0) return;
      yield index;
      from = index + quote.length;
    }
  }

  static String _spanKey(String code, int start, int end) =>
      '$code\u0000$start\u0000$end';
}
