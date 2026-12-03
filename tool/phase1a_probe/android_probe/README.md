# Android parity harness (measurement only)

Runs the 109-case Decima PII parity probe on a physical Android device. It is
the same pipeline as the desktop probe in [`../lib/main.dart`](../lib/main.dart),
but reads bundled inputs from app storage because Android processes have no
environment variables.

Results on the Galaxy S24 Ultra are in
`docs/evaluation/runs/2026-12-03-decima-pii-phase1a-android-s24ultra.md`.

Not part of the SDK; no production path uses this.

## Blocker: `hf_tokenizers` does not build for Android

Published `hf_tokenizers` 1.2.3 refuses `OS.android` in `hook/build.dart`, and it
publishes no Android prebuilt. The harness therefore needs a local fork with a
manually cross-compiled arm64 `libtokenizers_ffi.so`:

```bash
# 1) Cross-compile once (NDK r28c, API 21) inside the pub-cache package:
#    native/tokenizers_ffi -> cargo build --release --target aarch64-linux-android
#    and leave the result at:
#    $PUB_CACHE/hosted/pub.dev/hf_tokenizers-1.2.3/native/tokenizers_ffi/target/aarch64-linux-android/release/libtokenizers_ffi.so

# 2) Create the fork this pubspec points at:
cd tool/phase1a_probe/android_probe
./prepare_fork.sh

# 3) Assets (not checked in): tokenizer.json, pii_meta.json,
#    onnx/model_nbits8.onnx, and the Python reference JSONL.
mkdir -p assets
cp /path/to/decima-pii-v0.2.1/tokenizer.json assets/
cp /path/to/decima-pii-v0.2.1/pii_meta.json assets/
cp /path/to/decima-pii-v0.2.1/onnx/model_nbits8.onnx assets/
cp ../../../docs/evaluation/runs/2026-12-02-decima-pii-phase1a-python-ort128.jsonl \
  assets/reference.jsonl

flutter create --platforms=android --project-name phase1a_probe .
rm -f test/widget_test.dart
flutter pub get
flutter build apk --profile --target-platform android-arm64
adb install -r -t build/app/outputs/flutter-apk/app-profile.apk
adb shell am start -n com.example.phase1a_probe/.MainActivity
```

`--target-platform android-arm64` is required: the fork holds only the arm64
library, and a default build also asks the hook for 32-bit `arm`, which fails
with `local fork bundles only Android arm64; requested arm`.

The app copies the bundled assets into its support directory once, then writes
`files/result.jsonl` and `files/summary.json`. Read them with:

```bash
adb shell run-as com.example.phase1a_probe cat files/summary.json
adb shell run-as com.example.phase1a_probe cat files/result.jsonl > s24.jsonl
```

Compare `tokenIdsMatch`, `offsetsMatch`, `tagsMatch` and `spansMatch` per case
against the Python reference embedded in `reference.jsonl`.

## Notes

- The harness patches the tokenizer's root `truncation` setting in memory
  because `decima_pii.py` disables truncation and applies its own 256-token
  windows; `hf_tokenizers` has no truncation-toggle API.
- `summary.json` reports `VmHWM` as `rssPeakMb`. The probe keeps several copies
  of the 34 MB tokenizer JSON, so this peak is higher than a production path.
- Profile mode only. Android release mode needs R8 keep rules for
  `ai.onnxruntime.**` and has not been validated.
