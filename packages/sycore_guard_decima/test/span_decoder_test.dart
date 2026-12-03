import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:sycore_guard/sycore_guard.dart';
import 'package:sycore_guard_decima/sycore_guard_decima.dart';

void main() {
  group('byteToUtf16Map', () {
    test('maps ASCII one-to-one', () {
      expect(byteToUtf16Map('abc'), <int>[0, 1, 2, 3]);
    });

    test('maps Arabic, two UTF-8 bytes per UTF-16 unit', () {
      // Three letters: six bytes, three UTF-16 units. Odd byte indices land
      // inside a letter and stay -1 so a bad offset is caught.
      expect(byteToUtf16Map('رقم'), <int>[0, -1, 1, -1, 2, -1, 3]);
    });

    test('counts a non-BMP rune as two UTF-16 units', () {
      // a (1 byte) + 😀 (4 bytes, 2 units) + b (1 byte) = 6 bytes, 4 units.
      expect(byteToUtf16Map('a😀b'), <int>[0, 1, -1, -1, -1, 3, 4]);
    });

    test('rejects a byte offset inside a character', () {
      expect(
        () => utf16AtByte(byteToUtf16Map('رقم'), 1),
        throwsA(isA<StateError>()),
      );
    });
  });

  group('WindowPlan', () {
    test('a short input is one window at zero', () {
      expect(const WindowPlan().starts(10), <int>[0]);
      expect(const WindowPlan().starts(254), <int>[0]);
    });

    test('a long input overlaps and ends at the last token', () {
      final starts = const WindowPlan().starts(600);
      expect(starts.first, 0);
      expect(starts.last, 600 - 254);
      expect(starts[1] - starts[0], 192);
    });
  });

  group('decodeSpans', () {
    test('joins I- tags and trims surrounding punctuation', () {
      const text = 'Contact Mariam.';
      final spans = decodeSpans(
        text: text,
        offsets: const <List<int>>[
          [0, 7],
          [8, 14],
          [14, 15],
        ],
        tokenLabels: const <String>['O', 'B-PERSON_NAME', 'O'],
      );
      expect(spans, <ModelSpan>[
        const ModelSpan(
          start: 8,
          end: 14,
          label: 'PERSON_NAME',
          text: 'Mariam',
        ),
      ]);
    });

    test('skips a date with too few digits', () {
      final spans = decodeSpans(
        text: 'on 1 May',
        offsets: const <List<int>>[
          [3, 4],
          [5, 8],
        ],
        tokenLabels: const <String>['B-DATE_OF_BIRTH', 'I-DATE_OF_BIRTH'],
      );
      expect(spans, isEmpty);
    });

    test('skips an email without @', () {
      final spans = decodeSpans(
        text: 'mail me',
        offsets: const <List<int>>[
          [0, 4],
        ],
        tokenLabels: const <String>['B-EMAIL'],
      );
      expect(spans, isEmpty);
    });

    test('rejects a span that cuts a word', () {
      final spans = decodeSpans(
        text: 'xMariam',
        offsets: const <List<int>>[
          [1, 7],
        ],
        tokenLabels: const <String>['B-PERSON_NAME'],
      );
      expect(spans, isEmpty);
    });
  });

  group('109-case parity (tags + offsets → spans)', () {
    final file = File(
      '../../docs/evaluation/runs/'
      '2026-12-02-decima-pii-phase1a-python-ort128.jsonl',
    );

    test('the reference file exists', () {
      expect(
        file.existsSync(),
        isTrue,
        reason: 'Run from packages/sycore_guard_decima; ${file.path} is gone.',
      );
    });

    test('every case decodes to the reference spans exactly', () {
      final rows = file
          .readAsLinesSync()
          .where((line) => line.trim().isNotEmpty)
          .map((line) => jsonDecode(line) as Map<String, dynamic>)
          .toList();
      expect(rows, hasLength(109));

      var failures = 0;
      for (final row in rows) {
        final text = row['text'] as String;
        final offsets = (row['offsets'] as List)
            .map((pair) => (pair as List).cast<int>())
            .map(
              (pair) => <int>[
                _codepointToUtf16(text, pair[0]),
                _codepointToUtf16(text, pair[1]),
              ],
            )
            .toList(growable: false);
        final labels = (row['labels'] as List).cast<String>();
        final expected = (row['findings'] as List)
            .map((item) => item as Map<String, dynamic>)
            .map(
              (item) => <String, Object>{
                'start': _codepointToUtf16(text, item['start'] as int),
                'end': _codepointToUtf16(text, item['end'] as int),
                'label': item['label'] as String,
              },
            )
            .toList();

        final actual = decodeSpans(
          text: text,
          offsets: offsets,
          tokenLabels: labels,
        )
            .map(
              (span) => <String, Object>{
                'start': span.start,
                'end': span.end,
                'label': span.label,
              },
            )
            .toList();

        if (!_sameSpans(actual, expected)) {
          failures++;
          if (failures <= 5) {
            // ignore: avoid_print
            print('MISMATCH ${row['id']}: expected=$expected actual=$actual');
          }
        }
      }
      expect(failures, 0, reason: '$failures of ${rows.length} cases differ');
    });
  });

  group('DecimaClassifier', () {
    test('answers rules-only while the model is not ready', () async {
      final classification = await DecimaClassifier(
        _FakeExtractor(ready: false),
      ).classify('اسمي يوسف');
      expect(classification.findings, isEmpty);
      expect(classification.decidedBy, 'model-unavailable');
      expect(classification.tier, GuardTier.t4);
    });

    test('a model failure never becomes a block', () async {
      final classification = await DecimaClassifier(
        _FakeExtractor(ready: true, throwOnExtract: true),
      ).classify('اسمي يوسف');
      expect(classification.findings, isEmpty);
      expect(classification.decidedBy, 'model-error');
      expect(classification.isFailClosed, isFalse);
    });

    test('maps labels to stable codes with the model source', () async {
      final classification = await DecimaClassifier(
        _FakeExtractor(
          ready: true,
          spans: const <ModelSpan>[
            ModelSpan(start: 5, end: 9, label: 'PERSON_NAME', text: 'يوسف'),
            ModelSpan(start: 15, end: 25, label: 'PHONE', text: '0555123456'),
          ],
        ),
      ).classify('اسمي يوسف وهاتفي 0555123456');

      expect(classification.findings, hasLength(2));
      expect(classification.findings.first.code, 'PERSON_NAMED');
      expect(classification.findings.first.source, FindingSource.model);
      expect(classification.findings.last.code, 'CONTACT');
      expect(classification.tier, GuardTier.t2);
      expect(classification.decidedBy, 'model');
    });

    test('an unknown label is dropped, never guessed', () async {
      final classification = await DecimaClassifier(
        _FakeExtractor(
          ready: true,
          spans: const <ModelSpan>[
            ModelSpan(start: 0, end: 3, label: 'SOMETHING_NEW', text: 'abc'),
          ],
        ),
      ).classify('abc');
      expect(classification.findings, isEmpty);
      expect(classification.decidedBy, 'model');
    });
  });
}

bool _sameSpans(List<Map<String, Object>> a, List<Map<String, Object>> b) {
  String key(Map<String, Object> span) =>
      '${span['start']}\u0000${span['end']}\u0000${span['label']}';
  final left = a.map(key).toList()..sort();
  final right = b.map(key).toList()..sort();
  if (left.length != right.length) return false;
  for (var i = 0; i < left.length; i++) {
    if (left[i] != right[i]) return false;
  }
  return true;
}

int _codepointToUtf16(String text, int codePointOffset) {
  var utf16 = 0;
  var points = 0;
  for (final rune in text.runes) {
    if (points++ >= codePointOffset) break;
    utf16 += rune > 0xFFFF ? 2 : 1;
  }
  return utf16;
}

class _FakeExtractor implements SpanExtractor {
  _FakeExtractor({
    required this.ready,
    this.spans = const <ModelSpan>[],
    this.throwOnExtract = false,
  });

  final bool ready;
  final List<ModelSpan> spans;
  final bool throwOnExtract;

  @override
  bool get isReady => ready;

  @override
  Future<List<ModelSpan>> extract(String text) async {
    if (throwOnExtract) throw StateError('onnx failed');
    return spans;
  }
}
