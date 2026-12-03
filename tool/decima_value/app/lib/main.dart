// A40 harness: does the Decima model find what the rules miss?
//
// Runs two guards over the same corpus — rules-only and rules+model — and
// compares both against the corpus gold spans. The gold spans are known by
// construction (see tool/decima_value/generate_corpus.py), so this measures
// detection value, not model self-agreement.
//
// Required environment:
//   DECIMA_MODEL_DIR    directory with tokenizer.json, pii_meta.json, onnx/
//   DECIMA_VALUE_CASES  path to decima_value_corpus.jsonl
//   DECIMA_VALUE_OUT    path for the per-case JSONL (optional)
import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:sycore_guard/sycore_guard.dart';
import 'package:sycore_guard_decima/sycore_guard_decima.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  final modelDir = _env('DECIMA_MODEL_DIR');
  final casesPath = _env('DECIMA_VALUE_CASES');
  final outPath = Platform.environment['DECIMA_VALUE_OUT'];

  final cases = File(casesPath)
      .readAsLinesSync()
      .where((line) => line.trim().isNotEmpty)
      .map((line) => jsonDecode(line) as Map<String, dynamic>)
      .toList();

  final cold = Stopwatch()..start();
  final model = await DecimaModel.open(modelDirectory: modelDir);
  cold.stop();

  final rulesOnly = SycoreGuard();
  final combined = SycoreGuard(
    classifier: DecimaClassifier(model),
  );

  final rows = <String>[];
  final ruleScore = _Score();
  final modelScore = _Score();
  var ruleActionMissing = 0;
  var modelActionMissing = 0;

  for (final item in cases) {
    final text = item['text'] as String;
    final gold = (item['gold'] as List)
        .map((raw) => raw as Map<String, dynamic>)
        .map(
          (raw) => _Gold(
            start: raw['start'] as int,
            end: raw['end'] as int,
            category: raw['category'] as String,
            code: codeForSchemaCategory(raw['category'] as String),
          ),
        )
        .toList();

    final rulesDecision = await rulesOnly.check(
      text,
      direction: GuardDirection.egress,
    );
    final modelDecision = await combined.check(
      text,
      direction: GuardDirection.egress,
    );

    final ruleResult = _evaluate(gold, rulesDecision.findings);
    final modelResult = _evaluate(gold, modelDecision.findings);
    ruleScore.add(gold, ruleResult);
    modelScore.add(gold, modelResult);

    if (gold.isNotEmpty && rulesDecision.action == GuardAction.allow) {
      ruleActionMissing++;
    }
    if (gold.isNotEmpty && modelDecision.action == GuardAction.allow) {
      modelActionMissing++;
    }

    rows.add(
      jsonEncode({
        'id': item['id'],
        'kind': item['kind'],
        'locale': item['locale'],
        'gold': gold.length,
        'rules': ruleResult.toJson(),
        'model': modelResult.toJson(),
        'rulesAction': rulesDecision.action.name,
        'modelAction': modelDecision.action.name,
        'modelReason': modelDecision.reasonCode.name,
      }),
    );
  }

  final summary = <String, Object>{
    'cases': cases.length,
    'coldLoadMs': cold.elapsedMilliseconds,
    'rules': ruleScore.toJson(),
    'model': modelScore.toJson(),
    'actions': <String, Object>{
      'rulesAllowedDespiteGold': ruleActionMissing,
      'modelAllowedDespiteGold': modelActionMissing,
    },
    'valueGain': <String, Object>{
      'casesWhereRulesMissed': ruleScore.missedCases,
      'casesWhereModelFinds': modelScore.missedCases == 0
          ? ruleScore.missedCases
          : ruleScore.missedCases - modelScore.missedCases,
      'newFalsePositives': modelScore.falsePositives - ruleScore.falsePositives,
    },
    'provisional': true,
  };
  stderr.writeln('VALUE_SUMMARY ${jsonEncode(summary)}');

  if (outPath != null) {
    File(outPath).writeAsStringSync('${rows.join('\n')}\n');
    stderr.writeln('WROTE $outPath (${rows.length} rows)');
  }

  await model.close();
  exit(0);
}

String _env(String name) {
  final value = Platform.environment[name];
  if (value == null || value.isEmpty) {
    throw StateError('Set the $name environment variable.');
  }
  return value;
}

class _Gold {
  const _Gold({
    required this.start,
    required this.end,
    required this.category,
    required this.code,
  });

  final int start;
  final int end;
  final String category;
  final String code;
}

class _CaseResult {
  _CaseResult({required this.hits, required this.exact, required this.falsePositives});

  final List<String> hits;
  final int exact;
  final int falsePositives;

  Map<String, Object> toJson() => <String, Object>{
    'hits': hits,
    'exact': exact,
    'falsePositives': falsePositives,
  };
}

_CaseResult _evaluate(List<_Gold> gold, List<Finding> findings) {
  final hits = <String>[];
  var exact = 0;
  for (final item in gold) {
    final matches = findings.where(
      (f) =>
          f.code == item.code &&
          f.start < item.end &&
          item.start < f.end,
    );
    if (matches.isEmpty) continue;
    hits.add(item.category);
    if (matches.any((f) => f.start == item.start && f.end == item.end)) {
      exact++;
    }
  }
  final falsePositives = findings.where((finding) {
    for (final item in gold) {
      if (finding.start < item.end && item.start < finding.end) return false;
    }
    return true;
  }).length;
  return _CaseResult(hits: hits, exact: exact, falsePositives: falsePositives);
}

class _Score {
  int gold = 0;
  int detected = 0;
  int exact = 0;
  int falsePositives = 0;
  int missedCases = 0;
  final Map<String, int> goldByCategory = <String, int>{};
  final Map<String, int> hitByCategory = <String, int>{};

  void add(List<_Gold> gold, _CaseResult result) {
    for (final item in gold) {
      this.gold++;
      goldByCategory[item.category] = (goldByCategory[item.category] ?? 0) + 1;
    }
    detected += result.hits.length;
    exact += result.exact;
    falsePositives += result.falsePositives;
    for (final category in result.hits) {
      hitByCategory[category] = (hitByCategory[category] ?? 0) + 1;
    }
    if (gold.isNotEmpty && result.hits.isEmpty) missedCases++;
  }

  Map<String, Object> toJson() {
    final byCategory = <String, Map<String, Object>>{};
    for (final entry in goldByCategory.entries) {
      final hits = hitByCategory[entry.key] ?? 0;
      byCategory[entry.key] = <String, Object>{
        'gold': entry.value,
        'hit': hits,
        'recall': entry.value == 0 ? 0 : hits / entry.value,
      };
    }
    return <String, Object>{
      'gold': gold,
      'detected': detected,
      'exact': exact,
      'falsePositives': falsePositives,
      'missedCases': missedCases,
      'recall': gold == 0 ? 0 : detected / gold,
      'exactRate': gold == 0 ? 0 : exact / gold,
      'byCategory': byCategory,
    };
  }
}
