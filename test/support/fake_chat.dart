import 'package:flutter_edge_ai/flutter_edge_ai.dart';

/// A stand-in session that streams a scripted reply, so the guard's model stage
/// can be exercised without loading real weights.
///
/// `startTurn` is `@protected` with a concrete default in `flutter_edge_ai 2.6`,
/// so subclassing (not `implements`) inherits it and avoids needing the
/// non-public `EngineTurn` type.
class FakeSession extends InferenceModelSession {
  FakeSession(
    this.reply, {
    this.failOnAdd = false,
    this.failOnResponse = false,
  });

  final List<String> reply;
  final bool failOnAdd;
  final bool failOnResponse;

  final List<Message> queries = [];
  bool stopped = false;
  bool closed = false;

  @override
  Future<void> addQueryChunk(Message message) async {
    if (failOnAdd) throw StateError('the session is closed');
    queries.add(message);
  }

  @override
  Future<String> getResponse() async {
    if (failOnResponse) throw StateError('generation failed');
    return reply.join();
  }

  @override
  Stream<String> getResponseAsync() async* {
    if (failOnResponse) throw StateError('generation failed');
    for (final chunk in reply) {
      if (stopped) return;
      yield chunk;
    }
  }

  @override
  Future<int> sizeInTokens(String text) async => 0;

  @override
  Future<void> stopGeneration() async => stopped = true;

  @override
  SessionMetrics getSessionMetrics() => SessionMetrics();

  @override
  Future<void> close() async => closed = true;
}

/// Builds a chat whose sessions replay [reply] (a new one per
/// `clearHistory`, matching the real plugin's behaviour).
Future<InferenceChat> fakeChat(
  List<String> reply, {
  bool failOnAdd = false,
  bool failOnResponse = false,
  List<FakeSession>? sessions,
}) async {
  final chat = InferenceChat(
    sessionCreator: () async {
      final session = FakeSession(
        reply,
        failOnAdd: failOnAdd,
        failOnResponse: failOnResponse,
      );
      sessions?.add(session);
      return session;
    },
    maxTokens: 1024,
    tokenBuffer: 0,
  );
  // `createChat` initialises the first session; tests do the same.
  await chat.initSession();
  return chat;
}
