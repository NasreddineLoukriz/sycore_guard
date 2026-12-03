# SYcore Guard

`sycore_guard` is a Flutter/Dart SDK for checking text **before it leaves the
host** and **after a model reply arrives**. It has no UI, no network client, and
no persistent storage. The host decides how to present `ask`, obtains consent,
and owns any returned `MaskingMap`.

The on-device path uses a single structured LLM extraction for contextual
findings and intent, behind deterministic formal checks. Every model
quote is grounded against the original text before it can reach the policy
arbiter. If the engine cannot enforce the JSON Schema, the SDK falls back to a
schema-in-prompt request and applies the same grounding verifier.

---

## 🆕 What's New in This Release

### v0.2.0 — deterministic rule fixes
- 🧩 **Formal spans no longer overlap**: an IBAN/card/SSN/e-mail/credential is
  not also reported as a phone number.
- 🏦 **IBANs followed by words** are detected, and invalid IBANs stay silent.
- 🔐 **Credentials**: trailing `!` is kept, French `code secret … est …` works.
- 🪪 **ID documents**: numbers appended without `is`/`هي` are captured; a bare
  14-digit run is no longer a phone.
- 👤 **People**: `My brother smokes` no longer masks `smokes`; health/location
  words used as examples (`in a public health class`, `نروح للجامعة`) are not
  disclosures.
- 📊 A36 rules-only precision/recall improved on all seven categories, with no
  gold-label changes. See `docs/evaluation/A36.md` (in-corpus fit; a held-out
  set is still required before the model gate).

### API Improvements
- ✨ **`OnDeviceGuard.fromChat()`**: Wires the guard to a chat the host already owns
  - Useful when the host needs to show install progress, pick a backend, or
    rebuild the conversation after a failure
  - Example: `final guard = OnDeviceGuard.fromChat(chat, policy: GuardPolicy.standard);`

### Enhanced Detection
- 🛡️ **Prompt Injection Detection**: Added Arabic patterns and improved regex
- 🔗 **JavaScript URL Detection**: Catches `javascript:` URLs in HTML attributes
- 🌐 **Arabic Dialect Support**: Improved soft rules for Algerian dialect
  - Words like "خويا", "بابا", "ماما", "الضغط", "دوا"
- 🔍 **Better Credential Detection**: Fixed `pin` detection and added Darija possessives

### Documentation
- 📚 **New Documentation Files**:
  - `docs/03-السياسة-والبيانات.md` - Policy and data handling
  - `docs/04-الحزمة.md` - Package usage and architecture
  - `docs/05-التهديدات.md` - Threat model and protection scope
  - `docs/06-قرارات-المحكّم.md` - Decisions A1…A42
  - `docs/07-خطة-الإصلاحات-والإصدارات.md` - Release roadmap
  - `docs/08-بروتوكول-الإصدارات.md` - Release protocol
  - `docs/README.md` - Documentation guide
  - `docs/API.md` - API reference and integration guide

### Tests
- 🧪 **3 New Test Files**: Rules-only tests, fake chat helper, on-device guard tests
- 📈 **Improved Existing Tests**: Better coverage for edge cases

### A36 Evaluation
- 📊 **Real Model Measurement**: Qwen3-0.6B extracted 0 of 69 gold model spans
- ⚡ **Performance**: 4.2s mean / 5.7s p95 per sentence, 1.2GiB peak RSS
- ⚠️ **Known Issue**: Model prefers JSON completion over accurate extraction
- ✅ **Rules Remain Effective**: Deterministic checks still work perfectly

---

## Install

```yaml
dependencies:
  sycore_guard:
    git:
      url: https://github.com/NasreddineLoukriz/sycore_guard.git
      ref: v0.5.0
```

For local development inside this repository, use `path: ../sycore_guard`
instead.

### Optional on-device Decima model

The core package needs no model. If the app ships the model (~181 MB) and wants
contextual PII spans, add the separate package:

```yaml
dependencies:
  sycore_guard:
    git:
      url: https://github.com/NasreddineLoukriz/sycore_guard.git
      ref: v0.5.0
  sycore_guard_decima:
    git:
      url: https://github.com/NasreddineLoukriz/sycore_guard.git
      ref: v0.5.0
      path: packages/sycore_guard_decima
```

```dart
final warmUp = DecimaWarmUp(modelDirectory: modelDir);
final guard = SycoreGuard(classifier: warmUp.classifier);
// Rules answer immediately; model spans start when warmUp.isReady.
```

The host supplies `tokenizer.json`, `pii_meta.json` and
`onnx/model_nbits8.onnx`; see
[`packages/sycore_guard_decima/README.md`](packages/sycore_guard_decima/README.md)
for the Android R8 keep rules and measured costs.

The host supplies/registers the inference engine. `GuardModelInstaller` can
download, verify, and activate the default Qwen3-0.6B `.litertlm` weights from a
pinned URL, without the host hand-writing model-management code. See
[`docs/API.md`](docs/API.md) for the complete integration guide and
[`docs/README.md`](docs/README.md) for design decisions.

## Install the local model

`GuardModelInstaller` is optional: if the host already installed and activated a
compatible model, skip it. Add the LiteRT-LM engine package that matches the
host platform, register it, then install the model:

```dart
await FlutterEdgeAi.initialize(
  inferenceEngines: const [LiteRtLmEngine()],
);

final installer = GuardModelInstaller();
if (!await installer.isSupportedDevice()) {
  // Show "not supported"; do not start a download on an emulator or
  // unsupported ABI.
} else if (!await installer.isInstalled()) {
  await for (final event in installer.installAndActivate()) {
    showProgress(event.progress); // 0.0 → 1.0
    if (event.status == GuardInstallStatus.error) {
      showError(event.message);
      break;
    }
  }
}

if (await installer.isInstalled()) {
  final guard = await OnDeviceGuard.open();
  // ...
}
```

`installAndActivate` downloads from a commit-pinned Hugging Face URL, checks the
expected file size, and sets the model active. To use a mirror or another
`.litertlm` file, pass `modelUrl` and `modelId` (the install name without the
extension). Call `uninstall()` to delete the file and free its storage. Android
release builds need `INTERNET` permission; LiteRT-LM `.litertlm` is
`arm64-v8a`-only and needs `minSdk 30`.

### Measured cost and current quality

On the 2026-11-30 Linux x86_64 CPU run, the locally available **dynamic**
Qwen3-0.6B variant (329 MiB, SHA-256 `03e7da1e…d2856`) loaded in **1.7 s**,
used **~1.1 GiB** warm RSS (peak **1.2 GiB**), and took **4.2 s mean / 5.7 s
p95** per sentence (new chat per sentence; ~250-token prompt prefill dominates).
This is **not** the installer's default file: `GuardModelInstaller` pins a
613,722,264-byte Qwen3-0.6B `.litertlm`, which has not been measured here. On
the 125-case A36 corpus the dynamic variant extracted **0 of 69** gold model
spans and **0 false positives**, with no fail-closed result: every reply was
valid JSON with an empty `findings` array. The rules remain the effective
detector. See [`docs/evaluation/A36.md`](docs/evaluation/A36.md) before
enabling the model stage in production; the host should keep the deterministic
rules and consent flow regardless.

---

## Quick start: on-device model

```dart
await FlutterEdgeAi.initialize(
  inferenceEngines: const [LiteRtLmEngine()],
);

final guard = await OnDeviceGuard.open();
final result = await guard.chat('my number is 0663 12 34 56');

if (result.blocked) {
  // Nothing was sent. The SDK does not render this preview.
  showPreview(result.egress.transformedText);
} else if (result.needsConfirmation) {
  // Render the masked preview in host UI, then send that exact preview after
  // the user approves it.
  final approved = await askUser(result.egress.transformedText);
  if (approved) {
    final sent = await guard.sendApprovedMasked(result.egress);
    showReply(sent.text);
  }
} else {
  showReply(result.text); // ingress-checked and locally rehydrated
}

await guard.close();
```

`OnDeviceGuard.open()` uses the structured extractor when the loaded engine
supports it and otherwise uses its grounded prompt fallback. Extraction and
assistant chats are opened sequentially so the SDK does not require two active
model sessions at once.

---

## Quick start: host-owned chat

If you already own the chat session, use `fromChat()`:

```dart
final model = await FlutterEdgeAi.getActiveModel(maxTokens: 1024);
final chat = await model.openChat(
  temperature: 0.2,
  maxOutputTokens: 256,
);

final guard = OnDeviceGuard.fromChat(chat, policy: GuardPolicy.standard);
final result = await guard.chat('my number is 0663 12 34 56');

// ... same handling as above ...

await guard.close(); // closes the chat
```

---

## Check without sending

```dart
final guard = SycoreGuard();
final decision = await guard.check(
  'اتصل بي على 0663123456',
  direction: GuardDirection.egress,
  context: const GuardContext(intent: GuardIntent.verify),
);

switch (decision.action) {
  case GuardAction.block:
    // Do not send. A safe, irreversible preview is available.
    break;
  case GuardAction.ask:
    // Show `transformedText` (masked) and obtain explicit user approval.
    break;
  case GuardAction.pseudonymize:
    // Send only `transformedText`; keep `maskingMap` on the host if needed.
    break;
  case GuardAction.allow:
  case GuardAction.redact:
    // Follow the host's policy for these actions.
    break;
}
```

No UI callback is invoked by the SDK. `reasonCode`, `intent`, `findings`, and
`decidedBy` are machine-readable inputs for host presentation, logging, and
analytics. Do not log original text or `MaskingMap` values.

---

## What the host owns

- Registering an inference engine and deciding when to download the model
  (`GuardModelInstaller` is available for the default model).
- Rendering confirmation/blocked states and collecting consent.
- Keeping `MaskingMap` only as long as needed, and encrypting it if persisted.
- Supplying a `GuardTransport` if using `guard.wrap(transport)`.
- Enforcing server-side controls too: a client-side SDK is not a security
  boundary against a modified client.

---

## Detection and decision behavior

- Formal checks run first. Valid credentials, payment instruments, and IDs are
  invariant and block. Phone/email shape is formal detection but contextual
  policy: it is normally `ask`.
- Contextual findings with unknown intent ask. If the task needs the original
  value, the result is `ask`; if it does not, the SDK returns pseudonymized
  text. A host-supplied `Consent.allowContextual` can explicitly allow the
  original contextual value. Invariants are never overridden by intent/consent.
- A model finding that is not backed by a formal/soft rule is capped at `ask`.
- `ask` and `pseudonymize` always carry masked text and a `MaskingMap`.
- `ar-DZ` language rules are optional and provide reduced/degraded-mode
  coverage, not a guarantee of full dialect support.
- Decima/ONNX is not part of this package's active detection path.

---

## Tests

```bash
flutter test        # 226 tests, no model weights needed
```

The model stage is exercised through a scripted fake session; the rules,
policy, masking, ingress and transport layers are pure Dart tests.

---

## Documentation

- [`03-السياسة-والبيانات.md`](docs/03-السياسة-والبيانات.md) - Policy and data handling
- [`04-الحزمة.md`](docs/04-الحزمة.md) - Package usage and architecture
- [`05-التهديدات.md`](docs/05-التهديدات.md) - Threat model and protection scope
- [`06-قرارات-المحكّم.md`](docs/06-قرارات-المحكّم.md) - Decisions A1…A42
- [`07-خطة-الإصلاحات-والإصدارات.md`](docs/07-خطة-الإصلاحات-والإصدارات.md) - Release roadmap
- [`08-بروتوكول-الإصدارات.md`](docs/08-بروتوكول-الإصدارات.md) - Release protocol
- [`API.md`](docs/API.md) - API reference and integration guide
- [`evaluation/A36.md`](docs/evaluation/A36.md) - A36 evaluation corpus and methodology

---

## License

MIT
