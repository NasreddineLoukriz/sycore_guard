/// SYcore Guard — an egress/ingress guard for AI traffic.
///
/// The guard is **keyless**: it returns a [MaskingMap] to the host, and the
/// host stores that map (for the conversation only). It has no network and no
/// persistent storage of its own.
///
/// A host calls [SycoreGuard.check] before a request and after a reply, then
/// optionally wraps its transport with [SycoreGuard.wrap]:
///
/// ```dart
/// final guard = await OnDeviceGuard.open();      // on-device model stage
/// final result = await guard.chat(userText);     // egress → model → ingress
/// ```
///
/// The deterministic rules run first and always work; the model is a second
/// opinion supplied through the [Classifier] seam.
library;

export 'src/classifier/classifier.dart';
export 'src/classifier/llm_classifier.dart';
export 'src/classifier/quote_verifier.dart';
export 'src/classifier/rules_only.dart';
export 'src/classifier/structured_llm_classifier.dart';
export 'src/core/arbiter.dart';
export 'src/core/categories.dart';
export 'src/core/decision.dart';
export 'src/core/formal_checks.dart';
export 'src/core/policy.dart';
export 'src/core/types.dart';
export 'src/egress/egress_pipeline.dart';
export 'src/egress/masking.dart';
export 'src/egress/rules.dart';
export 'src/guard/edge_ai_structured_classifier.dart';
export 'src/guard/guard_logic.dart';
export 'src/guard/guard_service.dart';
export 'src/guard/model_classifier.dart';
export 'src/guard/structured_response_format.dart';
export 'src/ingress/injection.dart';
export 'src/ingress/ingress_pipeline.dart';
export 'src/ingress/sanitizers.dart';
export 'src/models/guard_model_installer.dart';
export 'src/on_device_guard.dart';
export 'src/sycore_guard.dart';
export 'src/transport/direct_transport.dart';
export 'src/transport/guard_transport.dart';
