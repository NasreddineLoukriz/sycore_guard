import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_edge_ai/flutter_edge_ai.dart';

import 'core/decision.dart';
import 'core/policy.dart';
import 'core/types.dart';
import 'guard/edge_ai_structured_classifier.dart';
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
/// [open] uses structured extraction and opens short-lived classifier and
/// assistant chats sequentially. [fromChat] keeps using the caller-owned chat
/// for the compatibility classifier and assistant turn.
class OnDeviceGuard {
  OnDeviceGuard._(this._chat, this.guard)
    : _client = guard.wrap(_CallbackTransport((text) => _reply(_chat!, text)));

  OnDeviceGuard._fromModel(
    InferenceModel model,
    this.guard, {
    required double temperature,
    required int replyMaxTokens,
  }) : _chat = null,
       _client = guard.wrap(
         _CallbackTransport(
           (text) => _replyWithModel(
             model,
             text,
             temperature: temperature,
             maxOutputTokens: replyMaxTokens,
           ),
         ),
       );

  /// The underlying guard, for callers that need [SycoreGuard.check] directly
  /// (for example to show a preview before sending).
  final SycoreGuard guard;

  final InferenceChat? _chat;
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
    SycoreGuard(
      policy: policy,
      classifier: GuardModelClassifier(chat: chat),
    ),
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
    // Structured extraction is the primary contextual detector (A7/A40). It
    // and the assistant response each open a short-lived chat, sequentially;
    // this avoids requiring two simultaneous model sessions. If the engine
    // refuses the JSON Schema, extraction falls back to the same grounded JSON
    // prompt (A42).
    final guard = SycoreGuard(
      policy: policy,
      classifier: EdgeAiStructuredClassifier(
        model: model,
        temperature: temperature,
      ),
    );
    return OnDeviceGuard._fromModel(
      model,
      guard,
      temperature: temperature,
      replyMaxTokens: replyMaxTokens,
    );
  }

  /// Egress check → on-device model → ingress check → local rehydration.
  ///
  /// Call it once to get the masked preview. After host consent, pass that
  /// exact egress decision to [sendApprovedMasked]. The legacy
  /// [approveMasked] flag only supports deterministic rules-only checks.
  Future<GuardedResult> chat(
    String text, {
    bool approveMasked = false,
    Map<String, String>? headers,
    MaskingMap? previousMaskingMap,
  }) => _client.chat(
    text,
    approveMasked: approveMasked,
    headers: headers,
    previousMaskingMap: previousMaskingMap,
  );

  /// Sends the exact masked preview after the host obtains approval.
  ///
  /// Use the egress decision that was shown to the user. This does not rerun
  /// model extraction, so a later model variation cannot turn the approval into
  /// a send of the original text.
  Future<GuardedResult> sendApprovedMasked(
    GuardDecision preview, {
    Map<String, String>? headers,
  }) => _client.sendApprovedMasked(preview, headers: headers);

  /// Checks one direction without sending anything.
  Future<GuardDecision> check(
    String text, {
    required GuardDirection direction,
    GuardContext? context,
    MaskingMap? previousMaskingMap,
  }) => guard.check(
    text,
    direction: direction,
    context: context,
    previousMaskingMap: previousMaskingMap,
  );

  /// Restores the values behind the tokens in a model reply.
  String rehydrate(String text, MaskingMap map) => guard.rehydrate(text, map);

  /// Releases any chat retained by [fromChat]. The model itself is owned by
  /// `flutter_edge_ai`; [open] opens and closes chats per turn.
  Future<void> close() => _chat?.close() ?? Future<void>.value();

  /// Opens a fresh assistant chat after the structured classifier has closed
  /// its session, so only one model session needs to be active at a time.
  static Future<String> _replyWithModel(
    InferenceModel model,
    String text, {
    required double temperature,
    required int maxOutputTokens,
  }) async {
    final chat = await model.openChat(
      modelType: ModelType.general,
      temperature: temperature,
      maxOutputTokens: maxOutputTokens,
    );
    try {
      return await _reply(chat, text);
    } finally {
      await chat.close();
    }
  }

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
