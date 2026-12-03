import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_onnxruntime/flutter_onnxruntime.dart';
import 'package:hf_tokenizers/hf_tokenizers.dart';
import 'package:path_provider/path_provider.dart';

const maxWindow = 256;
const stride = 192;

String _requiredEnvironment(String name) {
  final value = Platform.environment[name];
  if (value == null || value.isEmpty) {
    throw StateError('Set the $name environment variable.');
  }
  return value;
}

/// Android has no process environment; copy bundled inputs into app storage
/// once, then run the same parity code as the desktop probe.
Future<void> _copyAsset(String key, String destination) async {
  final file = File(destination);
  if (file.existsSync()) return;
  final data = await rootBundle.load(key);
  await file.writeAsBytes(
    data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
    flush: true,
  );
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final String modelDir;
  final String referencePath;
  final String outputPath;
  final String? summaryPath;
  if (Platform.isAndroid) {
    modelDir = (await getApplicationSupportDirectory()).path;
    await _copyAsset('assets/tokenizer.json', '$modelDir/tokenizer.json');
    await _copyAsset('assets/pii_meta.json', '$modelDir/pii_meta.json');
    await _copyAsset(
      'assets/model_nbits8.onnx',
      '$modelDir/model_nbits8.onnx',
    );
    await _copyAsset('assets/reference.jsonl', '$modelDir/reference.jsonl');
    referencePath = '$modelDir/reference.jsonl';
    outputPath = '$modelDir/result.jsonl';
    summaryPath = '$modelDir/summary.json';
  } else {
    modelDir = _requiredEnvironment('DECIMA_MODEL_DIR');
    referencePath = _requiredEnvironment('PHASE1A_REFERENCE_JSONL');
    outputPath = _requiredEnvironment('PHASE1A_RESULT_JSONL');
    summaryPath = null;
  }
  final modelPath = File('$modelDir/onnx/model_nbits8.onnx').existsSync()
      ? '$modelDir/onnx/model_nbits8.onnx'
      : '$modelDir/model_nbits8.onnx';
  final cold = Stopwatch()..start();
  final sourceTokenizerJson = File('$modelDir/tokenizer.json')
      .readAsStringSync();
  // decima_pii.py explicitly calls tokenizer.no_truncation() before encoding
  // and performs its own overlapping 254-token windows. hf_tokenizers currently
  // exposes no truncation-toggle API, so clear the single root serialization
  // setting before loading the otherwise unmodified tokenizer pipeline.
  final truncation = RegExp(r'"truncation"\s*:\s*\{[^{}]*\}');
  if (truncation.allMatches(sourceTokenizerJson).length != 1) {
    throw StateError('Expected exactly one root tokenizer truncation setting.');
  }
  final tokenizerJson = sourceTokenizerJson.replaceFirst(
    truncation,
    '"truncation":null',
  );
  final tokenizer = Tokenizer.fromBytes(
    Uint8List.fromList(utf8.encode(tokenizerJson)),
  );
  final config = jsonDecode(
    File('$modelDir/pii_meta.json').readAsStringSync(),
  ) as Map<String, dynamic>;
  final labels = (config['labels'] as List).cast<String>();
  final emptyIds = tokenizer.encode('', addSpecialTokens: true);
  final cls = tokenizer.tokenToId('[CLS]') ?? emptyIds.first;
  final sep = tokenizer.tokenToId('[SEP]') ?? emptyIds.last;
  final onnx = OnnxRuntime();
  final session = await onnx.createSession(
    modelPath,
    options: OrtSessionOptions(intraOpNumThreads: 6, interOpNumThreads: 1),
  );
  cold.stop();
  final rssAfterLoad = _rss();
  stderr.writeln(
    'session inputs=${session.inputNames} outputs=${session.outputNames}',
  );
  stderr.writeln('coldLoadMs=${cold.elapsedMicroseconds / 1000}');

  final rows = File(referencePath)
      .readAsLinesSync()
      .where((line) => line.trim().isNotEmpty)
      .map((line) => jsonDecode(line) as Map<String, dynamic>)
      .toList();
  final outputs = <String>[];
  final timings = <double>[];
  var tokenMismatches = 0;
  var offsetMismatches = 0;
  var tagMismatches = 0;
  var spanMismatches = 0;
  var longCaseCount = 0;
  var maxTokens = 0;
  var totalWindows = 0;

  // Warm up ONNX runtime separately from measured cases.
  await _inferAll(session, cls, sep, const <int>[101, 102], labels);
  final rssAfterWarm = _rss();

  for (final reference in rows) {
    final text = reference['text'] as String;
    final idsExpected = (reference['ids'] as List).cast<int>();
    final offsetsExpected = (reference['offsets'] as List)
        .map((item) => (item as List).cast<int>())
        .toList();
    final labelsExpected = (reference['labels'] as List).cast<String>();

    final sw = Stopwatch()..start();
    final encoded = tokenizer.encodeWithOffsets(text, addSpecialTokens: false);
    final ids = encoded.map((token) => token.id).toList(growable: false);
    final map = _byteToUtf16Map(text);
    final offsets = encoded
        .map(
          (token) => <int>[
            _atBoundary(map, token.start),
            _atBoundary(map, token.end),
          ],
        )
        .toList(growable: false);
    final pythonOffsets = _pythonOffsetsToUtf16(text, offsetsExpected);
    final rawLabels = await _inferAll(session, cls, sep, ids, labels);
    final findings = _decodeAndFilter(text, offsets, rawLabels);
    sw.stop();
    final elapsedMs = sw.elapsedMicroseconds / 1000;
    timings.add(elapsedMs);

    final idsEqual = _listEqual(ids, idsExpected);
    final offsetsEqual = _nestedEqual(offsets, pythonOffsets);
    final labelsEqual = _listEqual(rawLabels, labelsExpected);
    final expectedFindings = (reference['findings'] as List)
        .map((item) => item as Map<String, dynamic>)
        .map(
          (item) => <String, dynamic>{
            'start': _pythonOffsetToUtf16(text, item['start'] as int),
            'end': _pythonOffsetToUtf16(text, item['end'] as int),
            'label': item['label'],
            'text': item['text'],
          },
        )
        .toList();
    final spansEqual = _findingSetsEqual(findings, expectedFindings);

    if (!idsEqual) tokenMismatches++;
    if (!offsetsEqual) offsetMismatches++;
    if (!labelsEqual) tagMismatches++;
    if (!spansEqual) spanMismatches++;
    if (ids.length > maxTokens) maxTokens = ids.length;
    if (ids.length > maxWindow - 2) longCaseCount++;
    final windowCount = _windowStarts(ids.length).length;
    totalWindows += windowCount;

    outputs.add(
      jsonEncode({
        'id': reference['id'],
        'tokenCount': ids.length,
        'windowCount': windowCount,
        'tokenIdsMatch': idsEqual,
        'offsetsMatch': offsetsEqual,
        'tagsMatch': labelsEqual,
        'spansMatch': spansEqual,
        'ms': elapsedMs,
        'findings': findings,
      }),
    );
    if (!idsEqual || !offsetsEqual || !labelsEqual || !spansEqual) {
      stderr.writeln(
        'MISMATCH ${reference['id']}: ids=$idsEqual offsets=$offsetsEqual tags=$labelsEqual spans=$spansEqual',
      );
      if (!idsEqual) {
        stderr.writeln(
          '  ids expected=${idsExpected.length} actual=${ids.length}',
        );
      }
      if (!offsetsEqual) {
        stderr.writeln(
          '  offsets expected=${offsetsExpected.length} actual=${offsets.length}',
        );
      }
      if (!labelsEqual) {
        final diffs = <String>[];
        for (
          var i = 0;
          i < math.min(rawLabels.length, labelsExpected.length);
          i++
        ) {
          if (rawLabels[i] != labelsExpected[i]) {
            diffs.add('$i:${labelsExpected[i]}->${rawLabels[i]}');
          }
          if (diffs.length >= 8) break;
        }
        stderr.writeln('  tag diffs=$diffs');
      }
      if (!spansEqual) {
        stderr.writeln('  expected=$expectedFindings\n  actual=$findings');
      }
    }
  }
  File(outputPath).writeAsStringSync('${outputs.join('\n')}\n');

  final sortedTimings = [...timings]..sort();
  final p95 = sortedTimings[(sortedTimings.length * 0.95).ceil() - 1];
  final summary = <String, dynamic>{
    'cases': rows.length,
    'tokenMismatches': tokenMismatches,
    'offsetMismatches': offsetMismatches,
    'tagSequenceMismatches': tagMismatches,
    'spanLabelMismatches': spanMismatches,
    'casesOverWindow': longCaseCount,
    'maxTokens': maxTokens,
    'totalWindows': totalWindows,
    'coldLoadMs': cold.elapsedMicroseconds / 1000,
    'warmP95Ms': p95,
    'warmMeanMs': timings.reduce((a, b) => a + b) / timings.length,
    'rssAfterLoadMb': rssAfterLoad,
    'rssAfterWarmMb': rssAfterWarm,
    'rssAfterCasesMb': _rss(),
    'rssPeakMb': _peakRss(),
    'output': outputPath,
  };
  final encodedSummary = jsonEncode(summary);
  stderr.writeln(encodedSummary);
  if (summaryPath != null) {
    File(summaryPath).writeAsStringSync(encodedSummary);
    stdout.writeln('PHASE1A_DONE $summaryPath');
  }
  tokenizer.close();
  await session.close();
  exit(0);
}

List<int> _windowStarts(int tokenCount) {
  final bodyLength = maxWindow - 2;
  if (tokenCount <= bodyLength) return <int>[0];
  final starts = <int>[];
  for (var start = 0; start < tokenCount - bodyLength; start += stride) {
    starts.add(start);
  }
  starts.add(tokenCount - bodyLength);
  return starts;
}

Future<List<String>> _inferAll(
  OrtSession session,
  int cls,
  int sep,
  List<int> ids,
  List<String> labels,
) async {
  if (ids.isEmpty) return const <String>[];
  final predictions = List<int>.filled(ids.length, 0);
  final best = List<int>.filled(ids.length, -1);
  for (final start in _windowStarts(ids.length)) {
    final end = math.min(start + maxWindow - 2, ids.length);
    final slice = ids.sublist(start, end);
    final sequence = <int>[cls, ...slice, sep];
    final input = await OrtValue.fromList(Int64List.fromList(sequence), <int>[
      1,
      sequence.length,
    ]);
    final mask = await OrtValue.fromList(
      Int64List.fromList(List<int>.filled(sequence.length, 1)),
      <int>[1, sequence.length],
    );
    Map<String, OrtValue> result = <String, OrtValue>{};
    try {
      result = await session.run(<String, OrtValue>{
        'input_ids': input,
        'attention_mask': mask,
      });
      final logits = await result[session.outputNames.first]!.asFlattenedList();
      final classCount = labels.length;
      for (var local = 0; local < slice.length; local++) {
        final logitStart = (local + 1) * classCount;
        var argmax = 0;
        var maxScore = double.negativeInfinity;
        for (var clsIndex = 0; clsIndex < classCount; clsIndex++) {
          final score = (logits[logitStart + clsIndex] as num).toDouble();
          if (score > maxScore) {
            maxScore = score;
            argmax = clsIndex;
          }
        }
        final centrality = math.min(local, slice.length - 1 - local);
        if (centrality > best[start + local]) {
          best[start + local] = centrality;
          predictions[start + local] = argmax;
        }
      }
    } finally {
      await input.dispose();
      await mask.dispose();
      for (final value in result.values) {
        await value.dispose();
      }
    }
  }
  return predictions.map((id) => labels[id]).toList(growable: false);
}

List<int> _byteToUtf16Map(String text) {
  final bytes = utf8.encode(text);
  final map = List<int>.filled(bytes.length + 1, -1);
  var byteIndex = 0;
  var utf16Index = 0;
  map[0] = 0;
  for (final rune in text.runes) {
    final char = String.fromCharCode(rune);
    byteIndex += utf8.encode(char).length;
    utf16Index += rune > 0xFFFF ? 2 : 1;
    map[byteIndex] = utf16Index;
  }
  return map;
}

int _atBoundary(List<int> map, int byteOffset) {
  if (byteOffset < 0 || byteOffset >= map.length || map[byteOffset] < 0) {
    throw StateError(
      'Tokenizer offset $byteOffset is not a UTF-8 character boundary',
    );
  }
  return map[byteOffset];
}

List<List<int>> _pythonOffsetsToUtf16(String text, List<List<int>> offsets) =>
    offsets
        .map(
          (pair) => <int>[
            _pythonOffsetToUtf16(text, pair[0]),
            _pythonOffsetToUtf16(text, pair[1]),
          ],
        )
        .toList(growable: false);

int _pythonOffsetToUtf16(String text, int codePointOffset) {
  var utf16 = 0;
  var points = 0;
  for (final rune in text.runes) {
    if (points++ >= codePointOffset) break;
    utf16 += rune > 0xFFFF ? 2 : 1;
  }
  return utf16;
}

List<Map<String, dynamic>> _decodeAndFilter(
  String text,
  List<List<int>> offsets,
  List<String> tokenLabels,
) {
  final spans = <Map<String, dynamic>>[];
  Map<String, dynamic>? current;
  for (var i = 0; i < math.min(offsets.length, tokenLabels.length); i++) {
    final start = offsets[i][0];
    final end = offsets[i][1];
    final tag = tokenLabels[i];
    if (start == end) continue;
    if (tag == 'O') {
      if (current != null && text.substring(start, end).trim().isEmpty) {
        continue;
      }
      if (current != null) spans.add(current);
      current = null;
      continue;
    }
    final separator = tag.indexOf('-');
    if (separator <= 0) continue;
    final bio = tag.substring(0, separator);
    final type = tag.substring(separator + 1);
    if (current != null && bio == 'I' && current['label'] == type) {
      current['end'] = end;
    } else {
      if (current != null) spans.add(current);
      current = <String, dynamic>{'start': start, 'end': end, 'label': type};
    }
  }
  if (current != null) spans.add(current);

  final trimmed = <Map<String, dynamic>>[];
  for (final span in spans) {
    final label = span['label'] as String;
    var start = span['start'] as int;
    var end = span['end'] as int;
    while (start < end && _isTrimLeft(text.substring(start, start + 1))) {
      start++;
    }
    while (end > start && _isTrimRight(text, start, end, label)) {
      end--;
    }
    if (start >= end) continue;
    final value = text.substring(start, end);
    const minDigits = <String, int>{
      'PHONE': 6,
      'CARD': 12,
      'IBAN': 10,
      'NATIONAL_ID': 5,
      'PASSPORT': 5,
      'DATE_OF_BIRTH': 2,
      'IP_ADDRESS': 4,
    };
    if (minDigits.containsKey(label) &&
        RegExp(r'[0-9٠-٩۰-۹]').allMatches(value).length < minDigits[label]!) {
      continue;
    }
    if (label == 'EMAIL' && !value.contains('@')) continue;
    if ((label == 'PERSON_NAME' || label == 'ADDRESS') && value.length < 2) {
      continue;
    }
    final leftCut =
        start > 0 &&
        _isAlphaNumeric(text, start - 1) &&
        _isAlphaNumeric(text, start);
    final rightCut =
        end < text.length &&
        _isAlphaNumeric(text, end - 1) &&
        _isAlphaNumeric(text, end);
    if (leftCut || rightCut) continue;
    trimmed.add(<String, dynamic>{
      'start': start,
      'end': end,
      'label': label,
      'text': value,
    });
  }
  return trimmed;
}

bool _isTrimLeft(String char) =>
    char.trim().isEmpty || '«"\'\u200e\u200f\u200c'.contains(char);
bool _isTrimRight(String text, int start, int end, String label) {
  final char = text.substring(end - 1, end);
  const trail = '.,;:!?،؛؟»)"\'۔\u200e\u200f\u200c';
  if (!trail.contains(char)) return false;
  if (label == 'PERSON_NAME' && char == '.' && end >= 2) {
    final previous = text.substring(end - 2, end - 1);
    if (RegExp(r'\p{L}', unicode: true).hasMatch(previous) &&
        (end - 2 == start || text.substring(end - 3, end - 2) == ' ')) {
      return false;
    }
  }
  return true;
}

bool _isAlphaNumeric(String text, int offset) => RegExp(
  r'[\p{L}\p{N}]',
  unicode: true,
).hasMatch(text.substring(offset, offset + 1));

bool _listEqual(List a, List b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

bool _nestedEqual(List<List<int>> a, List<List<int>> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (!_listEqual(a[i], b[i])) return false;
  }
  return true;
}

bool _findingSetsEqual(
  List<Map<String, dynamic>> a,
  List<Map<String, dynamic>> b,
) {
  String key(Map<String, dynamic> item) =>
      '${item['start']}\u0000${item['end']}\u0000${item['label']}';
  final ka = a.map(key).toList()..sort();
  final kb = b.map(key).toList()..sort();
  return _listEqual(ka, kb);
}

double? _peakRss() {
  try {
    final line = File('/proc/self/status')
        .readAsLinesSync()
        .firstWhere((line) => line.startsWith('VmHWM:'));
    final kb = int.parse(RegExp(r'\d+').firstMatch(line)!.group(0)!);
    return kb / 1024;
  } catch (_) {
    return null;
  }
}

double? _rss() {
  try {
    final line = File('/proc/self/status')
        .readAsLinesSync()
        .firstWhere((line) => line.startsWith('VmRSS:'));
    final kb = int.parse(RegExp(r'\d+').firstMatch(line)!.group(0)!);
    return kb / 1024;
  } catch (_) {
    return null;
  }
}
