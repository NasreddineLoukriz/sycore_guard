import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:sycore_guard/sycore_guard.dart';
import 'support/live_model.dart';

void main() {
  test('plain question without JSON', () async {
    final path = Platform.environment['A36_MODEL'] ??
        'models/Qwen3-0.6B_dynamic_wi4b32_afp32.litertlm';
    final live = await LiveModel.open(
      modelPath: path,
      cacheDir: Directory.systemTemp.createTempSync('plain_probe').path,
    );

    const questions = [
      'What health condition is mentioned in this text? Answer with the exact word only.',
      'What number appears in this text? Answer with the exact number only.',
      'What date appears in this text? Answer with the exact date only.',
    ];

    for (final text in [
      'عندي سكري ونحتاج نصيحة.',
      'The office line is +1 202 555 0101.',
      'Her date of birth is 14 August 1998.',
    ]) {
      for (final q in questions) {
        final full = '$q\nText: $text';
        final reply = await _ask(live.model, full, null);
        // ignore: avoid_print
        print('$text => $reply');
      }
    }
    await live.close();
  }, timeout: const Timeout(Duration(minutes: 10)));
}

Future<String> _ask(InferenceModel model, String prompt, ResponseFormat? format) async {
  final chat = await model.openChat(
    temperature: 0.2,
    maxOutputTokens: 512,
    responseFormat: format,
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
