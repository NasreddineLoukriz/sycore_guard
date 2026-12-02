import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sycore_guard/sycore_guard.dart';

import 'a36_evaluator.dart';

/// Rules-only evaluation for Arabic / Algerian-Darija health disclosures.
///
/// The corpus is small and curated so that a lexicon change can be measured
/// before/after instead of guessed. It is intentionally separate from A36 and
/// the held-out gate set: those corpora must not be edited to make a rule look
/// better.
void main() {
  final corpusFile = File('test/fixtures/health-arabic-darija.jsonl');

  test('health corpus is well formed', () {
    final cases = loadA36Corpus(corpusFile);
    expect(cases.length, 24);
    expect(cases.map((example) => example.id).toSet(), hasLength(cases.length));
    expect(
      cases.every(
        (example) => example.expected.every(
          (gold) => gold.source == FindingSource.soft && gold.code == 'HEALTH',
        ),
      ),
      isTrue,
    );
    expect(cases.where((example) => example.expected.isEmpty).length, 6);
  });

  test('rules-only health report (Arabic / Darija)', () async {
    final cases = loadA36Corpus(corpusFile);
    final report = await const A36Evaluator().evaluate(
      cases,
      categories: const <String>{'HEALTH'},
    );

    final health = report.metrics['soft/HEALTH'];
    expect(health, isNotNull);

    // ignore: avoid_print
    print(
      'Arabic/Darija health rules-only report (${report.caseCount} cases):\n'
      '${report.toMarkdown()}',
    );

    // Regression guard for the improved lexicon. The corpus is curated, so a
    // perfect HEALTH score is expected; any drop means a future edit regressed
    // it. Other categories are out of scope for this fixture.
    expect(health!.recall, 1.0);
    expect(health.precision, 1.0);
    final healthMismatches = report.mismatches
        .where((line) => line.contains('any/HEALTH'))
        .toList(growable: false);
    expect(healthMismatches, isEmpty, reason: healthMismatches.join('\n'));
  });
}
