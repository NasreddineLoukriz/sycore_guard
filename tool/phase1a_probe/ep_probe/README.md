# Execution-provider probe (Android, measurement only)

Compares ONNX Runtime execution providers for the Decima PII model on a real
device: session-creation time and 256-token inference latency for CPU, CPU
without prepacking, XNNPACK, NNAPI, and QNN.

Not part of the SDK; no production path uses this.

## Run

```bash
flutter create --platforms=android --project-name ep_probe /tmp/ep_probe
cd /tmp/ep_probe
flutter pub add flutter_onnxruntime:^1.10.0 path_provider
mkdir -p assets
cp /path/to/decima-pii-v0.2.1/onnx/model_nbits8.onnx assets/
cp <this directory>/lib/main.dart lib/main.dart     # after creating the project
```

Add to `pubspec.yaml`:

```yaml
flutter:
  assets:
    - assets/model_nbits8.onnx
```

Then:

```bash
flutter build apk --profile
adb install -r build/app/outputs/flutter-apk/app-profile.apk
adb shell am start -n com.example.ep_probe/.MainActivity
adb shell run-as com.example.ep_probe cat app_flutter/ep-summary.json
```

The app copies the model to app storage once (reported as `prepareMs`, outside
the session timer) and writes `ep-summary.json`.

## Results

| Device | Raw output | Report |
|---|---|---|
| M2101K7BG (MT6785, mid-range) | `2026-12-03-decima-pii-phase1a-android-eps.json` | `2026-12-02-decima-pii-phase1a-android-m2101k7bg.md` |
| SM-S928B (Snapdragon 8 Gen 3) | `2026-12-03-decima-pii-phase1a-android-s24ultra-eps.json` | `2026-12-03-decima-pii-phase1a-android-s24ultra.md` |

On both devices no provider beat CPU: XNNPACK and NNAPI add a small overhead,
consistent with the int8 dynamically-quantized graph falling back to CPU.
`disable_prepacking` cuts session creation by ~15% but roughly doubles
inference latency. QNN is rejected at session creation
(`QNN execution provider is not supported in this build`) because
`flutter_onnxruntime` 1.10.0 depends on the plain
`com.microsoft.onnxruntime:onnxruntime-android` artifact, which does not bundle
the Qualcomm provider.
