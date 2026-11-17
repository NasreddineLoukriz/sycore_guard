import 'package:flutter_edge_ai/flutter_edge_ai.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sycore_guard/src/core/types.dart';
import 'package:sycore_guard/src/guard/model_classifier.dart';

/// A scripted session, so the model stage can be exercised without weights.
///
/// `startTurn` is `@protected` with a concrete default in
/// `flutter_edge_ai 2.6`, so subclassing (not `implements`) inherits it and
/// avoids needing the non-public `EngineTurn` type.
class _FakeSession extends InferenceModelSession {
  _FakeSession(this.reply, {this.failOnAdd = false});

  final List<String> reply;
  final bool failOnAdd;

  @override
  Future<void> addQueryChunk(Message message) async {
    if (failOnAdd) throw StateError('the session is closed');
  }

  @override
  Future<String> getResponse() async => reply.join();

  @override
  Stream<String> getResponseAsync() async* {
    for (final chunk in reply) {
      yield chunk;
    }
  }

  @override
  Future<int> sizeInTokens(String text) async => 0;

  @override
  Future<void> stopGeneration() async {}

  @override
  SessionMetrics getSessionMetrics() => SessionMetrics();

  @override
  Future<void> close() async {}
}

Future<InferenceChat> _chatFor(
  List<String> reply, {
  bool failOnAdd = false,
}) async {
  final chat = InferenceChat(
    sessionCreator: () async => _FakeSession(reply, failOnAdd: failOnAdd),
    maxTokens: 1024,
    tokenBuffer: 0,
  );
  await chat.initSession();
  return chat;
}

void main() {
  test('extracts an exact span from a structured model finding', () async {
    final classifier = GuardModelClassifier(
      chat: await _chatFor(['HEALTH: سكري']),
    );

    final result = await classifier.classify('عندي سكري');

    expect(result.isFailClosed, isFalse);
    expect(result.findings, hasLength(1));
    expect(result.findings.single.code, 'HEALTH');
    expect(result.findings.single.start, 5);
    expect(result.findings.single.end, 9);
  });

  test('an unlocatable structured finding fails closed', () async {
    final classifier = GuardModelClassifier(
      chat: await _chatFor(['HEALTH: قيمة غير موجودة']),
    );

    final result = await classifier.classify('رسالة عادية');

    expect(result.isFailClosed, isTrue);
    expect(result.findings, isEmpty);
  });

  test('keeps the rules spans and accepts a model SAFE', () async {
    final classifier = GuardModelClassifier(
      chat: await _chatFor(['The text is SAFE.']),
    );

    final result = await classifier.classify('عندي اكتئاب مشخص');

    expect(result.tier, GuardTier.t2);
    expect(result.isFailClosed, isFalse);
    expect(result.decidedBy, 'model');
    expect(result.findings.map((finding) => finding.code), contains('HEALTH'));
  });

  test('a model block without a span fails closed at T2', () async {
    final classifier = GuardModelClassifier(chat: await _chatFor(['BLOCKED']));

    final result = await classifier.classify('نص عادي');

    expect(result.tier, GuardTier.t2);
    expect(result.isFailClosed, isTrue);
    expect(result.decidedBy, 'model');
  });

  test('a positive verdict keeps the rules findings', () async {
    final classifier = GuardModelClassifier(
      chat: await _chatFor(['It contains personal data.']),
    );

    final result = await classifier.classify('عندي اكتئاب مشخص');

    expect(result.tier, GuardTier.t2);
    expect(result.isFailClosed, isTrue);
    expect(result.findings.map((finding) => finding.code), contains('HEALTH'));
  });

  test('a model failure is reported as retryable', () async {
    final classifier = GuardModelClassifier(
      chat: await _chatFor(['SAFE'], failOnAdd: true),
    );

    final result = await classifier.classify('نص عادي');

    expect(result.isFailClosed, isTrue);
    expect(result.decidedBy, 'model-error');
  });

  test('clean text plus a model SAFE stays T4', () async {
    final classifier = GuardModelClassifier(chat: await _chatFor(['SAFE']));

    final result = await classifier.classify('hello there');

    expect(result.tier, GuardTier.t4);
    expect(result.isFailClosed, isFalse);
    expect(result.findings, isEmpty);
  });
}
