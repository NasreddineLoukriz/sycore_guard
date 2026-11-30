import 'package:flutter_edge_ai/flutter_edge_ai.dart';

import '../classifier/structured_llm_classifier.dart';

/// The shared extraction schema as a `ResponseFormat` (A40/A42).
///
/// The schema is defined once in
/// `classifier/structured_llm_classifier.dart`, so the constrained-decoding
/// path and the prompt fallback cannot drift apart.
ResponseFormat structuredResponseFormat({
  String name = 'sycore_guard_extraction',
}) => ResponseFormat.jsonSchema(structuredExtractionSchema, name: name);
