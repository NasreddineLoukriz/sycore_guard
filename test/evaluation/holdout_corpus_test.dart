import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sycore_guard/sycore_guard.dart';

import 'a36_evaluator.dart';

/// The held-out set for the v0.3.0 model gate.
///
/// It is deliberately separate from A36: the A36 cases drove the v0.2.0 rule
/// fixes, so they can no longer measure generalisation. This corpus was written
/// afterwards, with the same source/category mix, and its texts are asserted to
/// be disjoint from A36.
void main() {
  final corpusFile = File('test/fixtures/holdout-evaluation.jsonl');
  final a36File = File('test/fixtures/a36-evaluation.jsonl');

  test('held-out corpus has 60–100 cases and is disjoint from A36', () {
    final cases = loadA36Corpus(corpusFile);
    expect(cases.length, 80);
    expect(cases.map((example) => example.id).toSet(), hasLength(cases.length));
    expect(
      cases.map((example) => example.locale).toSet(),
      containsAll(['ar-DZ', 'en', 'fr']),
    );
    expect(cases.where((example) => example.expected.isEmpty).length, 9);

    final a36Texts = loadA36Corpus(a36File)
        .map((example) => example.text)
        .toSet();
    for (final example in cases) {
      expect(
        a36Texts.contains(example.text),
        isFalse,
        reason: '${example.id} duplicates an A36 sentence',
      );
    }

    int count(FindingSource source) => cases.fold<int>(
      0,
      (total, example) =>
          total +
          example.expected.where((gold) => gold.source == source).length,
    );
    expect(count(FindingSource.formal), 24);
    expect(count(FindingSource.soft), 31);
    expect(count(FindingSource.model), 62);
  });

  test('held-out rules-only baseline produces a span report', () async {
    final cases = loadA36Corpus(corpusFile);
    final report = await const A36Evaluator().evaluate(cases);

    // No live model here: model metrics are intentionally absent.
    expect(report.caseCount, cases.length);
    expect(report.metrics.keys, contains('formal/CONTACT'));
    expect(report.metrics.keys, contains('soft/HEALTH'));
    expect(report.metrics.keys, contains('soft/PERSON_NAMED'));
    expect(report.metrics.keys, contains('soft/LOCATION'));
    expect(report.metrics.keys, isNot(contains('model/PERSON_NAMED')));
    expect(report.coverage.keys, contains('ALL'));
    expect(report.coverage.keys, contains('HEALTH'));
    expect(report.coverage.keys, contains('LOCATION'));

    // ignore: avoid_print
    print(
      'Held-out rules-only baseline (${report.caseCount} cases):\n'
      '${report.toMarkdown()}',
    );
  });
}
