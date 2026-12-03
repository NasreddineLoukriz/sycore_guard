# sycore_guard_decima

Opt-in on-device PII model for [`sycore_guard`](../..).

The core package stays dependency-free: rules, arbiter and the `Classifier`
seam work with no model, no ONNX and no tokenizer. This package adds the Decima
PII ONNX model and the HuggingFace tokenizer behind that seam.

**Do not add this package unless you ship the model.** The model directory is
~181 MB (147 MB quantized ONNX + 34 MB `tokenizer.json`), and loading it costs
~5–6 s and ~945 MiB peak RSS on a 6 GB mid-range phone.

## Install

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

The tokenizer comes from the `NasreddineLoukriz/tokenizers` fork (`v0.5.1`),
which carries the Android arm64 prebuilt (A44).

## Model files

The host installs the model; it is not published with the package. The
directory must contain:

```text
decima/
  tokenizer.json
  pii_meta.json
  onnx/model_nbits8.onnx
```

## Use

```dart
final warmUp = DecimaWarmUp(modelDirectory: modelDir);
final guard = SycoreGuard(classifier: warmUp.classifier);

// Answers immediately from the deterministic rules. Never waits for the model.
final now = await guard.check('اسمي يوسف', direction: GuardDirection.egress);

await warmUp.ready; // optional; the guard works before this completes
final later = await guard.check('اسمي يوسف', direction: GuardDirection.egress);
```

- The model warms up in the background (A43); a check before `isReady` answers
  with the rules alone.
- Model findings carry `FindingSource.model`, so the arbiter caps an
  unconfirmed detection at `ask`. Formal rules still block.
- A load or inference failure is caught and leaves the rules in charge.

Call `warmUp.dispose()` when the host is done for good (for example on app
shutdown); the process exit also releases the native session.

## Android release builds (R8)

ONNX Runtime is reached through JNI, so R8 cannot see the references. Keep the
runtime package in `android/app/proguard-rules.pro`:

```proguard
-keep class ai.onnxruntime.** { *; }
-keepclassmembers class ai.onnxruntime.** { *; }
-dontwarn ai.onnxruntime.**
```

This was verified with `isMinifyEnabled = true` and `isShrinkResources = true`
on arm64; see
[`docs/evaluation/runs/2026-12-03-decima-release-mode-android.md`](../../docs/evaluation/runs/2026-12-03-decima-release-mode-android.md).

## Measurements

- 109/109 decoder parity with the Python reference
  (`2026-12-02-decima-pii-phase1a-python-ort128.jsonl`).
- Value over rules on the provisional 201-case set: recall **33.7% → 97.4%**,
  exact match **20.9% → 96.9%**, **0** new false positives
  ([A40 report](../../docs/evaluation/runs/2026-12-03-decima-value-a40.md)).
- Release mode on M2101K7BG: cold init 5.26–5.92 s, warm p95 70–77 ms,
  peak 941–945 MiB.

The value corpus is **provisional**: templated gold spans, not yet reviewed by
the owner. Treat the numbers as a measurement, not a claim of generalization.

## Tests

```bash
cd packages/sycore_guard_decima
flutter test
```

The suite is ONNX-free: it checks the decoder against the 109 reference cases
and the classifier against a fake extractor.
