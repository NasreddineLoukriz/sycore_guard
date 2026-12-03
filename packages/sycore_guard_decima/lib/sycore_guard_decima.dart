/// Opt-in on-device PII model for `sycore_guard`.
///
/// The core package stays dependency-free; this package adds the Decima PII
/// ONNX model and the HuggingFace tokenizer. Import it only in builds that ship
/// the ~181 MB model (147 MB ONNX + 34 MB tokenizer).
///
/// ```dart
/// final warmUp = DecimaWarmUp(modelDirectory: modelDir);
/// final guard = SycoreGuard(classifier: warmUp.classifier);
/// // Rules answer immediately; model spans start appearing when `isReady`.
/// ```
library;

export 'src/decima_classifier.dart';
export 'src/decima_model.dart';
export 'src/span_decoder.dart';
