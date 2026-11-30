import 'package:flutter_edge_ai/flutter_edge_ai.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sycore_guard/sycore_guard.dart';

void main() {
  test('the shared extraction schema constructs in the supported dialect', () {
    final format = structuredResponseFormat();
    expect(format, isA<JsonSchemaResponseFormat>());
    expect(
      (format as JsonSchemaResponseFormat).schema,
      structuredExtractionSchema,
    );
    expect(
      _schemaKeywords(structuredExtractionSchema)
          .every(ResponseFormat.dialect.contains),
      isTrue,
    );
  });

  test('intent and finding categories are in the one schema', () {
    final schema = structuredExtractionSchema;
    final properties = schema['properties']! as Map<String, Object?>;
    expect(properties.keys, containsAll(['intent', 'findings']));

    final findingSchema = properties['findings']! as Map<String, Object?>;
    final itemSchema = findingSchema['items']! as Map<String, Object?>;
    final itemProperties = itemSchema['properties']! as Map<String, Object?>;
    expect(
      itemProperties.keys,
      containsAll(['quote', 'category', 'confidence']),
    );
    final categories =
        (itemProperties['category']! as Map<String, Object?>)['enum']!
            as List<String>;
    expect(categories, containsAll(['PHONE', 'EMAIL', 'CARD', 'HEALTH']));
  });
}

Iterable<String> _schemaKeywords(Map<String, Object?> schema) sync* {
  for (final entry in schema.entries) {
    if (entry.key == 'properties') {
      final properties = entry.value! as Map<String, Object?>;
      for (final propertySchema in properties.values) {
        yield* _schemaKeywords(propertySchema as Map<String, Object?>);
      }
      continue;
    }

    yield entry.key;
    if (entry.key == 'items') {
      yield* _schemaKeywords(entry.value! as Map<String, Object?>);
    }
  }
}
