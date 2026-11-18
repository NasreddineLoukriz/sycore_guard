import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_edge_ai/flutter_edge_ai.dart';

import 'core/decision.dart';
import 'core/policy.dart';
import 'core/types.dart';
import 'guard/guard_service.dart';
import 'guard/model_classifier.dart';
import 'sycore_guard.dart';
import 'transport/guard_transport.dart';

/// A ready-wired guard for an on-device model: the developer never has to
/// touch `flutter_edge_ai` chat objects, prompts or token streams.
///
/// ```dart
/// final guard = await OnDeviceGuard.open();
/// final result = await guard.chat('my number is 0663 12 34 56');
/// if (result.blocked) { /* nothing was sent */ }
/// print(result.text);
/// ```
///
/// The host still owns two things that cannot live in a package:
///
/// 1. **Registering the engine** — one line in `main()`:
///    `await FlutterEdgeAi.initialize(inferenceEngines: [LiteRtLmEngine()])`.
/// 2. **Providing the weights** — the model file must be installed and active;
///    this package only opens the active model.
///
/// The same chat drives both stages: the guard asks its question first (and
/// stops decoding as soon as the answer is decisive), then the safe text is
/// sent as the user turn.
class OnDeviceGuard {
  OnDeviceGuard._(this._chat, this.guard)
    : _client = guard.wrap(_CallbackTransport((text) => _reply(_chat, text)));

  /// The underlying guard, for callers that need [SycoreGuard.check] directly
  /// (for example to show a preview before sending).
  final SycoreGuard guard;

  final InferenceChat _chat;
  final GuardedClient _client;

  /// Upper bound for one assistant turn. The guard question has its own,
  /// smaller, cap inside [GuardService].
  static const int defaultReplyMaxTokens = 256;

  /// Wires the guard to a chat the host already owns.
  ///
  /// Use this instead of [open] when the host controls the session — for
  /// example to show install progress, pick the backend, or rebuild the
  /// conversation after a failure — while still getting the one-call
  /// [chat], [check] and [rehydrate] surface.
  static OnDeviceGuard fromChat(
    InferenceChat chat, {
    GuardPolicy policy = GuardPolicy.standard,
  }) => OnDeviceGuard._(
    chat,
    SycoreGuard(policy: policy, classifier: GuardModelClassifier(chat: chat)),
  );

  /// Opens the active on-device model and wires the guard to it.
  ///
  /// [contextWindow] is the model's context size (`.litertlm` needs at least
  /// 1024): it bounds the prompt, not the reply. [replyMaxTokens] bounds one
  /// assistant turn.
  static Future<OnDeviceGuard> open({
    int contextWindow = 1024,
    PreferredBackend preferredBackend = PreferredBackend.npu,
    int replyMaxTokens = defaultReplyMaxTokens,
    double temperature = 0.2,
    GuardPolicy policy = GuardPolicy.standard,
  }) async {
    final model = await FlutterEdgeAi.getActiveModel(
      maxTokens: contextWindow,
      preferredBackend: preferredBackend,
    );
    final chat = await model.openChat(
      modelType: ModelType.general,
      temperature: temperature,
      maxOutputTokens: replyMaxTokens,
    );

    return fromChat(chat, policy: policy);
  }

  /// Egress check → on-device model → ingress check → local rehydration.
  ///
  /// Call it once to get the masked preview, then again with
  /// [approveMasked] after the user consents (D12).
  Future<GuardedResult> chat(
    String text, {
    bool approveMasked = false,
    Map<String, String>? headers,
  }) => _client.chat(text, approveMasked: approveMasked, headers: headers);

  /// Checks one direction without sending anything.
  Future<GuardDecision> check(
    String text, {
    required GuardDirection direction,
    GuardContext? context,
  }) => guard.check(text, direction: direction, context: context);

  /// Restores the values behind the tokens in a model reply.
  String rehydrate(String text, MaskingMap map) => guard.rehydrate(text, map);

  /// Releases the chat. The model itself is owned by `flutter_edge_ai`.
  Future<void> close() => _chat.close();

  /// Sends one assistant turn and collects its streamed text.
  static Future<String> _reply(InferenceChat chat, String text) async {
    await chat.clearHistory();
    await chat.addQueryChunk(Message.text(text: text, isUser: true));

    final buffer = StringBuffer();
    final finished = Completer<void>();
    final timer = Timer(const Duration(minutes: 2), () {
      if (!finished.isCompleted) finished.complete();
    });

    late final StreamSubscription<ModelResponse> subscription;
    subscription = chat.generateChatResponseAsync().listen(
      (response) {
        if (response is TextResponse) buffer.write(response.token);
      },
      onError: (Object error, StackTrace stackTrace) {
        if (!finished.isCompleted) finished.completeError(error, stackTrace);
      },
      onDone: () {
        if (!finished.isCompleted) finished.complete();
      },
      cancelOnError: true,
    );

    try {
      await finished.future;
    } finally {
      timer.cancel();
      await subscription.cancel();
    }
    return buffer.toString().trim();
  }
}

/// Adapts a plain `String → String` callback to the guard's transport seam.
class _CallbackTransport implements GuardTransport {
  const _CallbackTransport(this._send);

  final Future<String> Function(String text) _send;

  @override
  Future<TransportResponse> send(TransportRequest request) async {
    final reply = await _send(request.text);
    if (kDebugMode && reply.isEmpty) {
      debugPrint('OnDeviceGuard: the model returned an empty reply.');
    }
    return TransportResponse(text: reply);
  }
}
