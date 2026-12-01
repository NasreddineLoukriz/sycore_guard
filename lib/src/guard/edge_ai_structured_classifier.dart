import 'dart:async';

import 'package:flutter_edge_ai/flutter_edge_ai.dart';

import '../classifier/classifier.dart';
import '../classifier/quote_verifier.dart';
import '../classifier/rules_only.dart';
import '../classifier/structured_llm_classifier.dart';
import 'structured_response_format.dart';

/// Runs the structured extraction through `flutter_edge_ai` and enforces the
/// shared JSON Schema when the engine supports it (A40/A42).
///
/// The order is fixed:
///
/// 1. ask the model for refusal **before** opening a session
///    ([InferenceModel.refusalFor]) — only when [useJsonSchema] is true.
/// 2. if the engine refuses the schema, fall back to the same prompt (which
///    embeds the schema) and the same [QuoteVerifier] (A42).
/// 3. every reply passes through [StructuredLlmClassifier], so grounding and
///    fail-closed behaviour are identical on both paths (A41).
///
/// Set [useJsonSchema] to `false` to bypass the strict schema and send a
/// free-form prompt instead; the reply still passes through [QuoteVerifier]
/// grounding (A41). This is useful for probing whether the schema itself is
/// what suppresses findings on small models.
///
/// The classifier owns the chats it opens and closes each one when the turn
/// ends. The caller owns [model].
///
/// ```dart
/// final classifier = EdgeAiStructuredClassifier(model: activeModel);
/// final guard = SycoreGuard(classifier: classifier);
/// ```
class EdgeAiStructuredClassifier implements Classifier {
  EdgeAiStructuredClassifier({
    required this.model,
    this.fallback = const RulesOnlyClassifier(),
    this.verifier = const QuoteVerifier(),
    this.maxChars = 1200,
    this.timeout = const Duration(seconds: 20),
    this.modelIntentConfidence = 0.8,
    this.temperature = 0.2,
    this.maxOutputTokens = 512,
    this.systemInstruction,
    this.instructionOverride,
    this.useJsonSchema = true,
  });

  final InferenceModel model;
  final Classifier fallback;
  final QuoteVerifier verifier;
  final int maxChars;
  final Duration timeout;
  final double modelIntentConfidence;
  final double temperature;
  final int maxOutputTokens;
  final String? systemInstruction;
  final String? instructionOverride;
  final bool useJsonSchema;

  late final StructuredLlmClassifier _classifier = StructuredLlmClassifier(
    generate: _generate,
    fallback: fallback,
    verifier: verifier,
    maxChars: maxChars,
    timeout: timeout,
    modelIntentConfidence: modelIntentConfidence,
    instructionOverride: instructionOverride,
  );

  @override
  Future<Classification> classify(String text) => _classifier.classify(text);

  /// Builds the prompt the model receives. Public so a host can log or test it
  /// without a loaded model.
  String buildPrompt(String text) => _classifier.buildPrompt(text);

  Future<String> _generate(String prompt) async {
    // When useJsonSchema is false, bypass the strict schema entirely and send a
    // free-form prompt. The reply still passes through QuoteVerifier grounding
    // in StructuredLlmClassifier.parse (A41).
    if (!useJsonSchema) {
      return _generateTurn(prompt, responseFormat: null);
    }

    final format = structuredResponseFormat();
    final refusal = model.refusalFor(format);
    if (refusal != null) {
      return _generateTurn(prompt, responseFormat: null);
    }
    try {
      return await _generateTurn(prompt, responseFormat: format);
    } on ResponseFormatUnsupportedException {
      // The engine changed its mind between the pre-check and opening (for
      // example because the backend was rebuilt). The prompt fallback keeps
      // the same schema and the same verifier (A42).
      return _generateTurn(prompt, responseFormat: null);
    }
  }

  Future<String> _generateTurn(
    String prompt, {
    required ResponseFormat? responseFormat,
  }) async {
    final chat = await model.openChat(
      temperature: temperature,
      maxOutputTokens: maxOutputTokens,
      systemInstruction: systemInstruction,
      responseFormat: responseFormat,
    );
    try {
      await chat.clearHistory();
      await chat.addQueryChunk(Message.text(text: prompt, isUser: true));

      final buffer = StringBuffer();
      await for (final response in chat.generateChatResponseAsync()) {
        if (response is TextResponse) buffer.write(response.token);
      }
      return buffer.toString();
    } finally {
      await chat.close();
    }
  }
}
