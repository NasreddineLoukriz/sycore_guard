import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_onnxruntime/flutter_onnxruntime.dart';
import 'package:path_provider/path_provider.dart';

/// Compares ONNX Runtime execution providers for the Decima PII model on a real
/// Android device. Measurement-only probe; not part of the SDK.
class Variant {
  const Variant(this.name, this.providers, this.intra, this.config);
  final String name;
  final List<OrtProvider> providers;
  final int intra;
  final Map<String, String> config;
}

const variants = <Variant>[
  Variant('cpu-4', [OrtProvider.CPU], 4, {}),
  Variant(
    'cpu-4-noprepack',
    [OrtProvider.CPU],
    4,
    {'session.disable_prepacking': '1'},
  ),
  Variant('xnnpack', [OrtProvider.XNNPACK, OrtProvider.CPU], 4, {}),
  Variant('nnapi', [OrtProvider.NNAPI, OrtProvider.CPU], 4, {}),
  Variant('qnn', [OrtProvider.QNN, OrtProvider.CPU], 4, {}),
];

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final docs = await getApplicationDocumentsDirectory();
  final model = File('${docs.path}/model_nbits8.onnx');

  final prepare = Stopwatch()..start();
  if (!model.existsSync()) {
    final data = await rootBundle.load('assets/model_nbits8.onnx');
    await model.writeAsBytes(
      data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
      flush: true,
    );
  }
  prepare.stop();

  final ort = OnnxRuntime();
  final ids = Int64List(256);
  for (var i = 0; i < ids.length; i++) {
    ids[i] = 1000 + (i * 37) % 250000;
  }
  final mask = Int64List(256)..fillRange(0, 256, 1);
  final idsValue = await OrtValue.fromList(ids, [1, 256]);
  final maskValue = await OrtValue.fromList(mask, [1, 256]);

  final results = <Map<String, dynamic>>[];
  for (final variant in variants) {
    final row = <String, dynamic>{
      'variant': variant.name,
      'providers': variant.providers.map((p) => p.name).toList(),
    };
    OrtSession? session;
    try {
      final create = Stopwatch()..start();
      session = await ort.createSession(
        model.path,
        options: OrtSessionOptions(
          intraOpNumThreads: variant.intra,
          interOpNumThreads: 1,
          providers: variant.providers,
          sessionConfigs: variant.config,
        ),
      );
      row['createMs'] = create.elapsedMicroseconds / 1000;

      final warm = await session.run({
        'input_ids': idsValue,
        'attention_mask': maskValue,
      });
      final logits = warm['logits'];
      row['outputShape'] = logits?.shape;
      final values = await logits?.asList();
      row['outputFinite'] = _finite(values);

      final times = <double>[];
      for (var i = 0; i < 5; i++) {
        final run = Stopwatch()..start();
        await session.run({'input_ids': idsValue, 'attention_mask': maskValue});
        times.add(run.elapsedMicroseconds / 1000);
      }
      times.sort();
      row['runMs'] = times;
      row['runMeanMs'] = times.reduce((a, b) => a + b) / times.length;
    } catch (error) {
      row['error'] = error.toString();
    } finally {
      await session?.close();
    }
    results.add(row);
    stderr.writeln(jsonEncode(row));
  }

  final summary = <String, dynamic>{
    'prepareMs': prepare.elapsedMicroseconds / 1000,
    'modelBytes': model.lengthSync(),
    'rssMb': _rss(),
    'peakRssMb': _peakRss(),
    'variants': results,
  };
  final output = '${docs.path}/ep-summary.json';
  File(output).writeAsStringSync(jsonEncode(summary));
  stdout.writeln('SUMMARY $output');
  stdout.writeln(jsonEncode(summary));
  exit(0);
}

bool _finite(Object? values) {
  if (values is! List) return false;
  for (final value in values) {
    if (value is List) {
      if (!_finite(value)) return false;
    } else if (value is num) {
      if (!value.isFinite) return false;
    }
  }
  return true;
}

double _peakRss() {
  for (final line in File('/proc/self/status').readAsLinesSync()) {
    if (line.startsWith('VmHWM:')) {
      return int.parse(line.split(RegExp(r'\s+'))[1]) / 1024;
    }
  }
  return -1;
}

double _rss() {
  for (final line in File('/proc/self/status').readAsLinesSync()) {
    if (line.startsWith('VmRSS:')) {
      return int.parse(line.split(RegExp(r'\s+'))[1]) / 1024;
    }
  }
  return -1;
}
