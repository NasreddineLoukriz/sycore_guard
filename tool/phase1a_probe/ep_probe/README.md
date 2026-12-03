# Execution-provider probe (Android, measurement only)

Compares ONNX Runtime execution providers for the Decima PII model on a real
device: session-creation time and 256-token inference latency for CPU,
CPU without prepacking, XNNPACK, and NNAPI.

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
the session timer) and writes `ep-summary.json`. Results from the M2101K7BG run
are in
`docs/evaluation/runs/2026-12-03-decima-pii-phase1a-android-eps.json` and are
summarized in the Phase 1a Android report. Neither provider beat CPU; the model
is int8 dynamically quantized and appears to fall back to CPU.
