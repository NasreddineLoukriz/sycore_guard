import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sycore_guard/sycore_guard.dart';

/// The behavior diagram is a normative spec, not decoration.
///
/// This test fails when the diagram and the code drift apart:
///
/// * a new `GuardAction` / `GuardReason` value without a diagram declaration;
/// * a reason code that becomes used (or unused) without updating the diagram;
/// * a missing page, a duplicate cell id, or an edge pointing at a missing
///   cell after a hand edit.
///
/// The machine-readable contract lives in an XML comment at the top of the
/// `.drawio` file, so it stays invisible in draw.io but is trivially parseable.
const String _diagramPath = 'docs/diagrams/guard-pipeline.drawio';

void main() {
  late String xml;
  late Map<String, Set<String>> contract;

  setUpAll(() {
    final file = File(_diagramPath);
    expect(
      file.existsSync(),
      isTrue,
      reason: 'The behavior diagram is missing: $_diagramPath',
    );
    xml = file.readAsStringSync();
    contract = _parseContract(xml);
  });

  test('declares every GuardAction value', () {
    expect(
      contract['actions'],
      GuardAction.values.map((action) => action.name).toSet(),
      reason: 'Update the actions: line in $_diagramPath',
    );
  });

  test('declares every GuardReason value', () {
    expect(
      contract['reasons'],
      GuardReason.values.map((reason) => reason.name).toSet(),
      reason: 'Update the reasons: line in $_diagramPath',
    );
  });

  test('declared unused reason codes match lib/src', () {
    final used = <String>{};
    for (final entity in Directory('lib/src').listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      final source = entity.readAsStringSync();
      for (final match
          in RegExp(r'GuardReason\.([A-Za-z_][A-Za-z0-9_]*)').allMatches(source)) {
        used.add(match.group(1)!);
      }
    }
    final unused = GuardReason.values
        .map((reason) => reason.name)
        .toSet()
        .difference(used);

    expect(
      contract['unused-reasons'],
      unused,
      reason:
          'A reason code is now used (or unused) in lib/src. Update the '
          'unused-reasons: line and, if behavior changed, the diagram.',
    );
  });

  test('declares the eight arbiter rules and marks what is not implemented',
      () {
    final rules = contract['rules']!;
    final unimplemented = contract['unimplemented-rules']!;

    expect(rules.length, 8);
    expect(unimplemented, isNotEmpty);
    expect(
      unimplemented.difference(rules),
      isEmpty,
      reason: 'unimplemented-rules must be a subset of rules',
    );
  });

  test('declares the same pages as the file', () {
    final declared = contract['pages']!;
    final actual = RegExp(r'<diagram\b[^>]*\bname="([^"]+)"')
        .allMatches(xml)
        .map((match) => match.group(1)!)
        .toSet();

    expect(declared, actual);
  });

  test('cell ids are unique and every edge endpoint exists', () {
    final pages =
        RegExp(r'<diagram\b[^>]*\bname="([^"]+)"[^>]*>([\s\S]*?)</diagram>')
            .allMatches(xml);

    for (final page in pages) {
      final name = page.group(1)!;
      final body = page.group(2)!;
      final cells = RegExp(r'<mxCell\b([^>]*)>')
          .allMatches(body)
          .map((match) => match.group(1)!)
          .toList();

      final ids = <String>{};
      for (final attributes in cells) {
        final id = RegExp(r'\bid="([^"]+)"').firstMatch(attributes)?.group(1);
        expect(id, isNotNull, reason: '$name: cell without an id');
        expect(ids.add(id!), isTrue,
            reason: '$name: duplicate cell id "$id"');
      }

      for (final attributes in cells) {
        if (!attributes.contains('edge="1"')) continue;
        for (final key in const <String>['source', 'target']) {
          final reference =
              RegExp('\\b$key="([^"]+)"').firstMatch(attributes)?.group(1);
          expect(reference, isNotNull,
              reason: '$name: edge without a $key');
          expect(ids.contains(reference), isTrue,
              reason: '$name: $key="$reference" points at a missing cell');
        }
      }
    }
  });
}

/// Parses the `<!-- sycore-guard-contract ... -->` block.
///
/// Format: one `key: value, value, ...` per line; other lines are ignored, so
/// the block can carry a short human note.
Map<String, Set<String>> _parseContract(String xml) {
  const marker = '<!-- sycore-guard-contract';
  final start = xml.indexOf(marker);
  expect(start, isNonNegative, reason: 'Missing the $marker comment');
  final end = xml.indexOf('-->', start);
  expect(end, greaterThan(start), reason: 'Unterminated contract comment');

  final contract = <String, Set<String>>{};
  for (final line in xml.substring(start, end).split('\n')) {
    final trimmed = line.trim();
    final colon = trimmed.indexOf(':');
    if (trimmed.isEmpty || colon <= 0) continue;
    final key = trimmed.substring(0, colon).trim();
    final value = trimmed.substring(colon + 1);
    contract[key] = value
        .split(',')
        .map((entry) => entry.trim())
        .where((entry) => entry.isNotEmpty)
        .toSet();
  }
  return contract;
}
