/// Loads the Decima PII model and turns text into spans.
///
/// Heavy by design: the ONNX session and the 34 MB tokenizer are the reason the
/// model path is opt-in and warmed up in the background (A43). Keep this file
/// out of the default `sycore_guard` import.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_onnxruntime/flutter_onnxruntime.dart';
import 'package:hf_tokenizers/hf_tokenizers.dart';

import 'decima_classifier.dart';
import 'span_decoder.dart';

/// A loaded Decima model: tokenizer, label map and ONNX session.
///
/// [open] is the only constructor. Once it returns, [isReady] is true and
/// [extract] is safe to call from any isolate that shares this object.
class DecimaModel implements SpanExtractor {
  DecimaModel._({
    required this._tokenizer,
    required this._session,
    required this._labels,
    required this._cls,
    required this._sep,
    required this.windowPlan,
  });


  /// Loads a model directory that contains `tokenizer.json`,
  /// `pii_meta.json` and `onnx/model_nbits8.onnx`.
  ///
  /// [intraOpThreads] and [interOpThreads] are passed to ONNX Runtime. Four and
  /// one measured best on the mid-range phone; pass fewer on a constrained
  /// device or to leave cores for the UI.
  static Future<DecimaModel> open({
    required String modelDirectory,
    int intraOpThreads = 4,
    int interOpThreads = 1,
    WindowPlan windowPlan = const WindowPlan(),
  }) async {
    final root = modelDirectory.endsWith(Platform.pathSeparator)
        ? modelDirectory
        : '$modelDirectory${Platform.pathSeparator}';

    final tokenizerFile = File('${root}tokenizer.json');
    final metaFile = File('${root}pii_meta.json');
    final onnxFile = File('${root}onnx${Platform.pathSeparator}model_nbits8.onnx');
    for (final file in [tokenizerFile, metaFile, onnxFile]) {
      if (!file.existsSync()) {
        throw StateError('Decima model file is missing: ${file.path}');
      }
    }

    final source = await tokenizerFile.readAsString();
    // `decima_pii.py` disables truncation and windows the input itself. The
    // package exposes no truncation toggle, so clear the one root setting.
    final truncation = RegExp(r'"truncation"\s*:\s*\{[^{}]*\}');
    if (truncation.allMatches(source).length != 1) {
      throw StateError(
        'Expected exactly one root tokenizer truncation setting in '
        '${tokenizerFile.path}.',
      );
    }
    final patched = source.replaceFirst(truncation, '"truncation":null');
    final tokenizer = Tokenizer.fromBytes(
      Uint8List.fromList(utf8.encode(patched)),
    );

    final meta = jsonDecode(await metaFile.readAsString());
    final labels = ((meta as Map<String, dynamic>)['labels'] as List)
        .cast<String>();
    final empty = tokenizer.encode('', addSpecialTokens: true);
    final cls = tokenizer.tokenToId('[CLS]') ?? empty.first;
    final sep = tokenizer.tokenToId('[SEP]') ?? empty.last;

    final runtime = OnnxRuntime();
    final session = await runtime.createSession(
      onnxFile.path,
      options: OrtSessionOptions(
        intraOpNumThreads: intraOpThreads,
        interOpNumThreads: interOpThreads,
      ),
    );

    return DecimaModel._(
      tokenizer: tokenizer,
      session: session,
      labels: labels,
      cls: cls,
      sep: sep,
      windowPlan: windowPlan,
    );
  }

  final Tokenizer _tokenizer;
  final OrtSession _session;
  final List<String> _labels;
  final int _cls;
  final int _sep;

  /// The window geometry this model was evaluated with.
  final WindowPlan windowPlan;

  bool _closed = false;

  /// True until [close] is called.
  @override
  bool get isReady => !_closed;

  /// Finds PII spans in [text].
  ///
  /// Throws only for a programming error; the classifier above catches every
  /// failure so a model fault never blocks a message.
  @override
  Future<List<ModelSpan>> extract(String text) async {
    if (_closed) throw StateError('The Decima model is closed.');
    if (text.isEmpty) return const <ModelSpan>[];

    final encoded = _tokenizer.encodeWithOffsets(
      text,
      addSpecialTokens: false,
    );
    if (encoded.isEmpty) return const <ModelSpan>[];

    final ids = encoded.map((token) => token.id).toList(growable: false);
    final map = byteToUtf16Map(text);
    final offsets = encoded
        .map(
          (token) => <int>[
            utf16AtByte(map, token.start),
            utf16AtByte(map, token.end),
          ],
        )
        .toList(growable: false);
    final tags = await _tagTokens(ids);
    return decodeSpans(text: text, offsets: offsets, tokenLabels: tags);
  }

  /// Runs the overlapping windows and keeps the most central prediction per
  /// token, the same vote the parity probe validated.
  Future<List<String>> _tagTokens(List<int> ids) async {
    final predictions = List<int>.filled(ids.length, 0);
    final best = List<int>.filled(ids.length, -1);
    final classCount = _labels.length;

    for (final start in windowPlan.starts(ids.length)) {
      final end = math.min(start + windowPlan.bodyLength, ids.length);
      final slice = ids.sublist(start, end);
      final sequence = <int>[_cls, ...slice, _sep];
      final shape = <int>[1, sequence.length];

      final input = await OrtValue.fromList(
        Int64List.fromList(sequence),
        shape,
      );
      final mask = await OrtValue.fromList(
        Int64List.fromList(List<int>.filled(sequence.length, 1)),
        shape,
      );
      Map<String, OrtValue> result = const <String, OrtValue>{};
      try {
        result = await _session.run(<String, OrtValue>{
          'input_ids': input,
          'attention_mask': mask,
        });
        final logits = await result[_session.outputNames.first]!
            .asFlattenedList();
        for (var local = 0; local < slice.length; local++) {
          final logitStart = (local + 1) * classCount;
          var argmax = 0;
          var maxScore = double.negativeInfinity;
          for (var index = 0; index < classCount; index++) {
            final score = (logits[logitStart + index] as num).toDouble();
            if (score > maxScore) {
              maxScore = score;
              argmax = index;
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
    return predictions
        .map((index) => _labels[index])
        .toList(growable: false);
  }

  /// Releases the native session and tokenizer. Safe to call twice.
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    _tokenizer.close();
    await _session.close();
  }
}

/// Starts loading [DecimaModel] immediately and exposes a classifier that is
/// usable before the model is ready.
///
/// This is the A43 contract in code: [classifier] never waits, answers with the
/// rules-only path while [isReady] is false, and switches to model spans once
/// the background load finishes. A load failure is retained in [error] and
/// leaves the rules in charge.
class DecimaWarmUp {
  DecimaWarmUp({
    required this.modelDirectory,
    this.intraOpThreads = 4,
    this.interOpThreads = 1,
    this.confidence = 0.8,
  }) {
    classifier = DecimaClassifier(_Extractor(this), confidence: confidence);
    _load();
  }

  /// Directory with `tokenizer.json`, `pii_meta.json` and `onnx/`.
  final String modelDirectory;
  final int intraOpThreads;
  final int interOpThreads;

  /// Confidence reported for model spans.
  final double confidence;

  /// The classifier to pass to `SycoreGuard(classifier: ...)`.
  late final DecimaClassifier classifier;

  final Completer<void> _ready = Completer<void>();
  DecimaModel? _model;

  /// Completes when the load finishes, successfully or not.
  Future<void> get ready => _ready.future;

  /// True once the model can answer.
  bool get isReady => _model?.isReady ?? false;

  /// The load error, if the model could not be opened.
  Object? get error => _error;
  Object? _error;

  Future<void> _load() async {
    try {
      _model = await DecimaModel.open(
        modelDirectory: modelDirectory,
        intraOpThreads: intraOpThreads,
        interOpThreads: interOpThreads,
      );
    } on Object catch (error) {
      _error = error;
    } finally {
      if (!_ready.isCompleted) _ready.complete();
    }
  }

  /// Closes the model, if it ever loaded.
  Future<void> dispose() async {
    await _ready.future;
    await _model?.close();
    _model = null;
  }
}

class _Extractor implements SpanExtractor {
  _Extractor(this.warmUp);

  final DecimaWarmUp warmUp;

  @override
  bool get isReady => warmUp.isReady;

  @override
  Future<List<ModelSpan>> extract(String text) async {
    final model = warmUp._model;
    if (model == null) return const <ModelSpan>[];
    return model.extract(text);
  }
}
