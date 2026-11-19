# SYcore Guard

A keyless **egress/ingress guard for AI traffic**, with an on-device model stage.

The guard checks what leaves the device before it reaches a model, and what
comes back before it reaches the user. It is **keyless**: it returns a
`MaskingMap` to the host and never stores it.

```dart
final guard = await OnDeviceGuard.open();          // wires the on-device model
final result = await guard.chat('my number is 0663 12 34 56');

if (result.blocked) {
  showPreview(result.egress.transformedText);      // nothing was sent
} else {
  showReply(result.text);                          // ingress-checked, rehydrated
}
```

## Install

```yaml
dependencies:
  sycore_guard:
    path: ../sycore_guard          # local
    # git: { url: <repo>, ref: v0.1.0 }   # once published
```

The demo app is [`../sy_step`](../sy_step) (HabitSafe / Sy_step); the design
notes, the decision cards (D1…D27) and the threat model are in
[`docs/`](docs/README.md).

## What the host must provide

Two things cannot live in a package:

1. **The engine.** Register it once, in `main()`:

   ```dart
   await FlutterEdgeAi.initialize(
     inferenceEngines: const [LiteRtLmEngine()],
   );
   ```

2. **The weights.** Install the model file and make it active
   (`FlutterEdgeAi`'s model manager). This package never ships weights.

If you already own an `InferenceModel`, use the explicit form:

```dart
final model = await FlutterEdgeAi.getActiveModel(maxTokens: 1024);
final chat = await model.openChat(modelType: ModelType.general);
// Keep the host's own progress, backend or retry wiring, and still get
// `chat()`, `check()` and `rehydrate()` from the one-call surface:
final guard = OnDeviceGuard.fromChat(chat);
```

The bare seam is still there when you do not want the model at all:

```dart
final guard = SycoreGuard(classifier: GuardModelClassifier(chat: chat));
```

## What it does

| Stage | Behaviour |
|---|---|
| Deterministic rules | phone, e-mail, payment cards (Luhn), IBAN, government IDs, credentials — English, Arabic, French forms |
| Model (second opinion) | asks a 0.6B-class model for `TAG: exact text` spans; fail-closed on timeout, error or an unlocatable tag |
| Egress | allows, masks (pseudonyms) or blocks; a block never reaches the provider |
| Ingress | sanitizes the reply, detects prompt-injection signals, and rehydrates only the tokens in the host's map |
| Policy | T1 (credentials/money/IDs) blocks by default; T2+ asks or masks |

## What it does not do

- It does **not** store the masking map. The host keeps it (per conversation).
- It does **not** call the network itself. Sending is a `GuardTransport` the
  host supplies (`DirectTransport` for any client).
- It is **not** a server-side boundary: a client-side guard can be bypassed by
  code that talks to the provider directly (D27). `GuardTransport` is the seam
  where a relay can enforce the same policy later.

## Tests

```bash
flutter test        # 150 tests, no model weights needed
```

The model stage is exercised through a scripted fake session; the rules,
policy, masking, ingress and transport layers are pure Dart tests.
