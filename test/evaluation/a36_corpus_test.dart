import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sycore_guard/sycore_guard.dart';

import 'a36_evaluator.dart';

void main() {
  final corpusFile = File('test/fixtures/a36-evaluation.jsonl');

  test('A36 corpus has 100–200 curated, source-labelled examples', () {
    final cases = loadA36Corpus(corpusFile);
    expect(cases.length, 125);
    expect(cases.map((example) => example.id).toSet(), hasLength(cases.length));
    expect(
      cases.map((example) => example.locale).toSet(),
      containsAll([
        'ar-DZ',
        'ar-DZ+en',
        'ar-DZ+fr',
        'ar-DZ+Arabizi',
        'en',
        'fr',
      ]),
    );
    expect(cases.where((example) => example.expected.isEmpty).length, 51);
    expect(
      cases
          .where(
            (example) => example.expected.any(
              (gold) => gold.source == FindingSource.formal,
            ),
          )
          .length,
      26,
    );
    expect(
      cases
          .where(
            (example) => example.expected.any(
              (gold) => gold.source == FindingSource.soft,
            ),
          )
          .length,
      28,
    );
    expect(
      cases
          .where(
            (example) => example.expected.any(
              (gold) => gold.source == FindingSource.model,
            ),
          )
          .length,
      61,
    );
    expect(
      cases.fold<int>(0, (count, example) => count + example.expected.length),
      131,
    );
  });

  test('formal and ar-DZ degraded-mode baseline produces a span report', () async {
    final cases = loadA36Corpus(corpusFile);
    final report = await const A36Evaluator().evaluate(cases);

    // This runner has no live LLM, so model metrics are intentionally absent.
    // The corpus contains 20 model-only cases plus model gold labels for
    // contextual cases also covered by formal/soft rules.
    expect(report.caseCount, cases.length);
    expect(report.metrics.keys, contains('formal/CONTACT'));
    expect(report.metrics.keys, contains('soft/HEALTH'));
    expect(report.metrics.keys, contains('soft/PERSON_NAMED'));
    expect(report.metrics.keys, contains('soft/LOCATION'));
    expect(report.metrics.keys, isNot(contains('model/PERSON_NAMED')));
    // Printed output is captured by `flutter test -r expanded` and can be copied
    // into the dated evaluation record after review.
    // ignore: avoid_print
    print(
      'A36 rules-only baseline (${report.caseCount} cases):\n${report.toMarkdown()}',
    );
  });

  test(
    'corpus loader rejects a gold quote absent from its source sentence',
    () {
      expect(
        () => A36Case.fromJson(const <String, Object?>{
          'id': 'bad-span',
          'locale': 'en',
          'text': 'This is a clean sentence.',
          'expected': [
            {'source': 'model', 'code': 'PERSON_NAMED', 'quote': 'Mariam'},
          ],
        }),
        throwsFormatException,
      );
    },
  );
}
