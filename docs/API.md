# SDK API and integration guide

This guide describes the public contract and host responsibilities for
`sycore_guard`. The SDK is an engine: it returns a decision and transformed
text. It does **not** show dialogs, render previews, or silently send requests.

## Choose an integration path

### On-device convenience wrapper (recommended)

Register an engine, install/activate weights through `GuardModelInstaller` (or
the host's own `flutter_edge_ai` flow), then open the ready-wired guard:

```dart
await FlutterEdgeAi.initialize(
  inferenceEngines: const [LiteRtLmEngine()],
);

final installer = GuardModelInstaller();
if (!await installer.isSupportedDevice()) {
  // Unsupported platform, emulator, or ABI: do not download.
} else if (!await installer.isInstalled()) {
  await for (final event in installer.installAndActivate()) {
    showProgress(event.progress);
    if (event.status == GuardInstallStatus.error) {
      showError(event.message);
      break;
    }
  }
}

final guard = await OnDeviceGuard.open();
final result = await guard.chat(userText);
await guard.close();
```

`GuardModelInstaller` defaults to the pinned
`litert-community/Qwen3-0.6B` LiteRT-LM file. Pass `modelUrl` and `modelId` for
a mirror or another `.litertlm` model; `modelId` is the install name without
the extension. `installAndActivate()` emits
`downloading → verifying → activating → ready`, and reports failures as a final
`error` event with a message instead of throwing from the stream. The stream is
single-subscription, and a second concurrent install is refused.
`isInstalled()` is true only when the file is installed **and** active, because
`OnDeviceGuard.open()` reads the active model. `uninstall()` deletes the file
and is a no-op when nothing is installed.

`isSupportedDevice()` rejects web, Android emulators, non-`arm64-v8a` Android
devices, and iOS simulators by default. A host that has qualified a different
target can inject `deviceSupportCheck`. Android release builds need the
`INTERNET` permission; LiteRT-LM `.litertlm` requires `minSdk 30`.

`OnDeviceGuard.open()` uses `EdgeAiStructuredClassifier`. It asks
`InferenceModel.refusalFor(format)` before opening a structured chat; if the
engine cannot enforce the schema, it uses the schema-in-prompt fallback. Both
paths pass through the same quote grounding verifier. Model extraction and the
assistant turn use sequential, short-lived chats.

Measured cost of that path (2026-11-30, Linux x86_64 CPU, the locally available
dynamic Qwen3-0.6B variant, 329 MiB / SHA-256 `03e7da1e…d2856`):
1.7 s load, 4.2 s mean / 5.7 s p95 per sentence, ~1.1 GiB warm RSS (1.2 GiB
peak). This is not the installer's default 613,722,264-byte file, which has not
been measured. On the 125-case A36 corpus the dynamic variant extracted 0 of 69
model spans with no fail-closed result. Keep the deterministic rules and the
consent UI active; do not treat the model stage as a working contextual detector
until a new run passes the A36 gate. Details and raw records are in
[`evaluation/A36.md`](evaluation/A36.md).

`OnDeviceGuard.fromChat(chat)` remains available for an already-open chat. A
chat cannot have its response format changed after opening, so this compatibility
path uses the older tag-line classifier. Use `open()` or explicitly pass
`EdgeAiStructuredClassifier` to `SycoreGuard` for structured extraction.

### Pure policy API

Use `SycoreGuard.check` when the host owns transport and presentation:

```dart
final guard = SycoreGuard(); // deterministic rules-only fallback by default
final decision = await guard.check(
  userText,
  direction: GuardDirection.egress,
  context: const GuardContext(intent: GuardIntent.verify),
);
```

To supply a structured on-device model:

```dart
final model = await FlutterEdgeAi.getActiveModel(maxTokens: 1024);
final guard = SycoreGuard(
  classifier: EdgeAiStructuredClassifier(model: model),
);
```

Or inject a pure-Dart generator for tests/custom model stacks:

```dart
final classifier = StructuredLlmClassifier(
  generate: (prompt) => myModel.generate(prompt),
);
final guard = SycoreGuard(classifier: classifier);
```

The generator returns the model's JSON string. Even without constrained
JSON-schema decoding, the SDK validates the response shape, category enum,
required properties, bounds, and grounding before considering a result.

## Decision contract

`GuardDecision.action` determines what the host may do:

| Action | Host behavior | `transformedText` |
|---|---|---|
| `allow` | May send/show according to host policy | Original text, with token-injection syntax escaped |
| `ask` | Pause, show the masked preview, collect consent | Masked tokens plus a reversible `maskingMap` |
| `pseudonymize` | Send/show the masked text | Masked tokens plus a reversible `maskingMap` |
| `redact` | Send/show only if host policy permits | Irreversible `X` runs |
| `block` | Do not send/show as model input | Safe preview; invariants use irreversible redaction |

`ask` is safe if a host accidentally uses the returned preview: the original
sensitive values are not in `transformedText`. `ask` and `pseudonymize` both
return masked text; their purpose is different, not their data exposure.

Inspect these machine-readable fields rather than parsing English `reason`:

- `reasonCode`: stable `GuardReason` enum; render a localized host message.
- `intent`: the host-declared or accepted model intent used by the arbiter.
- `findings`: category, source (`formal`, `soft`, `model`, `host`), span, tier,
  and detector confidence.
- `decidedBy`: concise audit source; do not treat it as a user-facing message.
- `isFailClosed`: the classifier/verifier failed and the decision errs toward
  protection.
- `supportResources`: a self-harm support signal; the host should show local
  support resources while following its own crisis policy.

A fail-closed result that cannot be safely located may be a `block` with
`[MESSAGE_HELD_FOR_REVIEW]`; it must never be auto-sent.

## Per-call intent and consent

Intent is per check, never stored on a `SycoreGuard` instance:

```dart
const GuardContext(intent: GuardIntent.verify)
```

Values:

- `chat`, `report`, `code`: the task does not normally need the original
  contextual value, so contextual findings are pseudonymized.
- `verify`: the task needs the value, so the result asks for confirmation.
- `other` or omitted: ambiguous; contextual data asks.

These are policy inputs, not commands from untrusted message text. Invariant
categories—credentials/secrets, validated payment data, and identity documents—
block regardless of intent or consent.

After an `ask`, the host can explicitly approve sending an original contextual
value by rechecking with consent:

```dart
final approved = await guard.check(
  userText,
  direction: GuardDirection.egress,
  context: const GuardContext(
    intent: GuardIntent.verify,
    consent: Consent.allowContextual,
  ),
);

if (approved.action == GuardAction.allow && approved.hostAllowed) {
  await transport.send(TransportRequest(text: approved.transformedText));
}
```

The host must only set `Consent.allowContextual` after actual user consent.
Consent cannot override a formal invariant or a fail-closed classification.

`GuardedClient.chat(..., approveMasked: true)` preserves its deterministic
rules-only convenience behavior when the fresh check is still `ask`. With a
model/custom classifier—or if the fresh result no longer asks—it fails closed,
because a boolean cannot bind approval to a particular preview. For model flows,
use `sendApprovedMasked` with the exact decision whose masked preview the host
displayed.

## Masking map and conversation lifecycle

The host owns the reversible map and must avoid logging it. To keep token
numbers stable between turns, pass the previous map into a check and retain the
returned map for the conversation:

```dart
final first = await guard.check(
  text,
  direction: GuardDirection.egress,
  previousMaskingMap: conversationMap,
);
conversationMap = conversationMap.merge(first.maskingMap);
```

Only restore values in the host's map, and only on locally displayed text. If
the host persists a map, encrypt it and delete it when the conversation ends.
The SDK itself does not encrypt, store, or transmit the map.

## Rules-only and optional locale packs

The package works without a model:

```dart
final guard = SycoreGuard();
```

By default, the rules-only classifier includes the optional `ar-DZ` language
pack as reduced coverage. To turn off linguistic heuristics while keeping
formal egress rules enabled:

```dart
final classifier = const RulesOnlyClassifier(
  localePacks: <LocalePack>[],
);
final guard = SycoreGuard(classifier: classifier);
```

Locale packs are not proof of full language/dialect support. The SDK's formal
checks remain active whether a locale pack is present or not.

## Classification and schema details

The structured response has one object containing `intent` and `findings`.
Every finding contains `quote`, `category`, and `confidence`. The schema uses
only the `flutter_edge_ai` supported dialect; it deliberately avoids `pattern`,
`format`, and `oneOf`. Formal arithmetic/shape checks (Luhn and IBAN mod-97)
remain code, not schema constraints.

`QuoteVerifier` enforces the grounding boundary:

- quotes must be present in the input;
- offsets are computed from the original text, not accepted from the model;
- ungrounded/malformed quotes are dropped;
- if the drop ratio exceeds 20%, the result is fail-closed;
- Arabic digit normalization and whitespace folding still produce source-text
  offsets, so masking uses exactly the user's original substring.

For engines without schema enforcement, the prompt fallback validates the same
closed category enum and object keys, then invokes the same verifier. Schema
support is backend/model-specific; do not infer it from the `flutter_edge_ai`
package version alone.

## Transport wrapper

For hosts that already have a transport:

```dart
final client = guard.wrap(myGuardTransport);
final preview = await client.chat(userText);
if (preview.needsConfirmation) {
  final approved = await askUser(preview.egress.transformedText);
  if (approved) {
    final sent = await client.sendApprovedMasked(preview.egress);
  }
}
```

The wrapper does not own HTTP configuration or credentials. `DirectTransport`
is a small adapter; production hosts should plug in their own transport or
relay.

## Limitations and security boundary

- This is not a UI or a network service; `ask` presentation and user consent are
  host responsibilities.
- A client-side SDK cannot stop a modified app from bypassing the SDK. Enforce
  critical policy at a trusted server/relay too.
- Model detection is probabilistic. Grounding prevents invented spans from
  being used, but it does not prove that the model found every sensitive value.
- `ar-DZ` is a reduced-mode enhancement, not a coverage guarantee. Use a
  measured evaluation corpus before changing thresholds.
- The SDK does not bundle Decima/ONNX weights, a tokenizer, or model artifacts.

## Tests

```bash
flutter analyze
flutter test
```

The tests use deterministic fakes; no model weights or network access are
required.
