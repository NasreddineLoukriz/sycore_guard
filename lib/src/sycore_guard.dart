import 'classifier/classifier.dart';
import 'classifier/rules_only.dart';
import 'core/decision.dart';
import 'core/policy.dart';
import 'core/types.dart';
import 'egress/egress_pipeline.dart';
import 'egress/masking.dart';
import 'egress/rules.dart';
import 'ingress/injection.dart';
import 'ingress/ingress_pipeline.dart';
import 'ingress/sanitizers.dart';
import 'transport/guard_transport.dart';

/// The public guard facade.
///
/// ```dart
/// final guard = SycoreGuard();
///
/// final decision = await guard.check(
///   'أختي مريم عندها سكري',
///   direction: GuardDirection.egress,
/// );
/// if (decision.isBlocked) return;
///
/// // The host encrypts the map (for example with SyCore) and keeps it for the
/// // conversation. The guard never stores it (D17/D24).
/// final map = decision.maskingMap;
/// final reply = await model.send(decision.transformedText);
/// final readable = guard.rehydrate(reply, map);
/// ```
///
/// The guard is **keyless**: it produces a [MaskingMap] and returns it to the
/// host. It has no network, no disk and no Flutter dependency.
class SycoreGuard {
  SycoreGuard({
    GuardPolicy policy = GuardPolicy.standard,
    Classifier? classifier,
    IngressClassifier? ingressClassifier,
    EgressRules rules = const EgressRules(),
    IngressSanitizers sanitizers = const IngressSanitizers(),
    InjectionScanner injectionScanner = const InjectionScanner(),
  }) : policy = policy,
       classifier = classifier ?? const RulesOnlyClassifier(),
       ingressClassifier =
           ingressClassifier ?? const RulesOnlyIngressClassifier(),
       _egress = EgressPipeline(
         policy: policy,
         classifier: classifier ?? const RulesOnlyClassifier(),
         rules: rules,
       ),
       _ingress = IngressPipeline(
         policy: policy,
         classifier: ingressClassifier ?? const RulesOnlyIngressClassifier(),
         sanitizers: sanitizers,
         injectionScanner: injectionScanner,
       );

  final GuardPolicy policy;
  final Classifier classifier;
  final IngressClassifier ingressClassifier;

  final EgressPipeline _egress;
  final IngressPipeline _ingress;

  /// Checks [text] in one direction.
  ///
  /// Egress: what may be sent to the model. Ingress: what may be shown from the
  /// model's reply.
  ///
  /// [context] carries per-call inputs: [GuardContext.intent] (A3) and
  /// [GuardContext.consent] (A23).
  Future<GuardDecision> check(
    String text, {
    required GuardDirection direction,
    GuardContext? context,
    MaskingMap? previousMaskingMap,
  }) {
    return switch (direction) {
      GuardDirection.egress => _egress.inspect(
        text,
        context: context,
        previousMaskingMap: previousMaskingMap,
      ),
      GuardDirection.ingress => _ingress.inspect(text),
    };
  }

  /// Restores the values behind the tokens in a model reply.
  ///
  /// Only exact tokens present in [map] are replaced; a token the user typed
  /// was escaped before sending, so it cannot be rehydrated by accident.
  String rehydrate(String text, MaskingMap map) =>
      const Pseudonymizer().rehydrate(text, map);

  /// Wraps a transport with an egress check, the call, an ingress check, and
  /// local rehydration.
  GuardedClient wrap(GuardTransport transport) =>
      GuardedClient(guard: this, transport: transport);
}

/// The result of one guarded round-trip.
class GuardedResult {
  const GuardedResult({
    required this.egress,
    required this.text,
    this.ingress,
    this.sentText,
    this.statusCode,
    this.error,
  });

  final GuardDecision egress;
  final GuardDecision? ingress;

  /// The text the host should show: ingress-sanitized and rehydrated.
  final String text;

  /// The exact text sent to the provider (tokens, not values).
  final String? sentText;

  final int? statusCode;

  /// Set when the transport itself failed. The guard does not hide transport
  /// errors behind a security verdict.
  final Object? error;

  bool get blocked => egress.isBlocked || (ingress?.isBlocked ?? false);

  bool get needsConfirmation => egress.needsConfirmation && ingress == null;

  bool get isFailClosed =>
      egress.isFailClosed || (ingress?.isFailClosed ?? false);

  bool get succeeded => error == null && !blocked;

  MaskingMap get maskingMap => egress.maskingMap;
}

/// A transport wrapper that enforces the egress and ingress checks.
///
/// It is a convenience layer: a host can call [SycoreGuard.check] directly.
/// For a user-approved preview, call [sendApprovedMasked] with the exact
/// `GuardDecision` that was displayed. `chat(approveMasked: true)` is only a
/// convenience re-check and fails closed if that new decision becomes `allow`.
class GuardedClient {
  const GuardedClient({required this.guard, required this.transport});

  final SycoreGuard guard;
  final GuardTransport transport;

  Future<GuardedResult> chat(
    String text, {
    bool approveMasked = false,
    Map<String, String>? headers,
    MaskingMap? previousMaskingMap,
  }) async {
    final egress = await guard.check(
      text,
      direction: GuardDirection.egress,
      previousMaskingMap: previousMaskingMap,
    );

    if (egress.isBlocked) {
      return GuardedResult(egress: egress, text: egress.transformedText);
    }
    // A boolean cannot bind approval to a preview the user saw. Preserve the
    // old convenience only when detection is deterministic and the current
    // result is still the masked `ask`; model/custom classifiers can change
    // between calls, so those callers must pass the exact decision instead.
    if (approveMasked) {
      if (guard.classifier is RulesOnlyClassifier && egress.needsConfirmation) {
        return _send(egress, headers: headers);
      }
      final held = _unboundApproval(egress);
      return GuardedResult(egress: held, text: held.transformedText);
    }

    if (egress.needsConfirmation) {
      return GuardedResult(egress: egress, text: egress.transformedText);
    }

    return _send(egress, headers: headers);
  }

  /// Sends the exact masked preview returned by an earlier `ask` decision.
  ///
  /// This does not re-run the classifier, so model variation cannot replace
  /// the approved masked text with a later unmasked `allow`. Pass the original
  /// [GuardDecision] returned by `check` or by the first `chat` result.
  Future<GuardedResult> sendApprovedMasked(
    GuardDecision preview, {
    Map<String, String>? headers,
  }) {
    if (preview.direction != GuardDirection.egress ||
        preview.action != GuardAction.ask ||
        preview.maskingMap.isEmpty) {
      throw ArgumentError.value(
        preview,
        'preview',
        'Expected an egress ask decision with a masked preview.',
      );
    }
    return _send(preview, headers: headers);
  }

  Future<GuardedResult> _send(
    GuardDecision egress, {
    Map<String, String>? headers,
  }) async {
    final sentText = egress.transformedText;
    final TransportResponse response;
    try {
      response = await transport.send(
        TransportRequest(
          text: sentText,
          headers: headers ?? const <String, String>{},
        ),
      );
    } catch (error) {
      return GuardedResult(
        egress: egress,
        text: '',
        sentText: sentText,
        error: error,
      );
    }

    final ingress = await guard.check(
      response.text,
      direction: GuardDirection.ingress,
    );

    if (ingress.isBlocked) {
      return GuardedResult(
        egress: egress,
        ingress: ingress,
        text: ingress.transformedText,
        sentText: sentText,
        statusCode: response.statusCode,
      );
    }

    return GuardedResult(
      egress: egress,
      ingress: ingress,
      text: guard.rehydrate(ingress.transformedText, egress.maskingMap),
      sentText: sentText,
      statusCode: response.statusCode,
    );
  }

  static GuardDecision _unboundApproval(GuardDecision current) => GuardDecision(
    direction: GuardDirection.egress,
    action: GuardAction.block,
    transformedText: '[MESSAGE_HELD_FOR_REVIEW]',
    reason: 'A prior masked preview is required to send after approval.',
    decidedBy: 'guarded-client:unbound-approval',
    findings: current.findings,
    reasonCode: GuardReason.failClosed,
    isFailClosed: true,
    intent: current.intent,
  );
}
