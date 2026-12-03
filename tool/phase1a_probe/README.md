# Decima Phase 1a parity probe (desktop only)

This isolated Flutter app compares the Dart `hf_tokenizers` + `flutter_onnxruntime`
path with the Python `decima_pii` reference. It is experimental measurement code,
not part of `sycore_guard`'s public API or default pipeline. Model files are not
checked in.

## Requirements

- Flutter 3.50+ / Dart 3.14+
- Linux desktop with glibc 2.34+
- Decima PII model files v0.2.1, from the pinned snapshot used in the Phase 0
  report (`model_nbits8.onnx`, `tokenizer.json`, `pii_meta.json`, and
  `decima_pii.py`)
- Python 3.13 with `onnxruntime==1.28.0`, `tokenizers==0.23.3`, and
  `numpy==2.5.5`. ORT 1.28.0 matches `flutter_onnxruntime 1.10.0`; comparing
  against the Phase 0 Python ORT 1.32.0 gave small quantized-label differences.

## Run

From the repository root, set `DECIMA_MODEL_DIR` to the model snapshot directory:

```bash
python3.13 -m venv /tmp/phase1a-python
/tmp/phase1a-python/bin/pip install \
  onnxruntime==1.28.0 tokenizers==0.23.3 numpy==2.5.5

export DECIMA_MODEL_DIR=/path/to/decima-pii-v0.2.1
export SYCORE_ROOT="$PWD"
export PHASE1A_REFERENCE_JSONL=/tmp/phase1a-reference.jsonl
export PHASE1A_RESULT_JSONL=/tmp/phase1a-dart-results.jsonl

/tmp/phase1a-python/bin/python tool/phase1a_probe/python/reference.py
cd tool/phase1a_probe
flutter pub get
flutter run -d linux --release
```

The Python reference includes the 80 holdout + 24 Arabic/Darija health cases and
five extra probes: Arabic diacritics, Arabic-Indic digits, Arabizi, and two texts
that tokenize beyond 256 tokens. Supplemental cases are stress tests, not new
gold labels. The Dart app reports exact token-ID, offset, raw BIO-tag, and final
span/label parity plus cold-load time, warm per-case latency, and process RSS.

The serialized tokenizer has a root-level 256-token truncation setting, while
`decima_pii.py` disables truncation and applies its own overlapping windows.
`hf_tokenizers` currently has no truncation-toggle API, so this probe clears
that setting in-memory before loading. Do not copy this probe into production
without resolving that API/packaging detail.

## Tokenizer cold-load bench (`rust_bench/`)

`rust_bench/` isolates where tokenizer initialization time goes, using the same
`tokenizers` 0.20.4 crate and release profile as `hf_tokenizers` 1.2.3. It is not
part of any shipped path.

```bash
cd tool/phase1a_probe/rust_bench
cargo build --release

# JSON parse cost (what hf_tokenizers does on load)
./target/release/parse_bench /path/to/tokenizer.json

# Synthetic pre-resolved input: vocab strings + resolved merge ids
python3 gen_floor_bin.py /path/to/tokenizer.json /tmp/floor.bin
./target/release/floor_bench /tmp/floor.bin    # lower bound: runtime maps only
./target/release/builder_bench /tmp/floor.bin  # prototype via public BpeBuilder
```

For the phone, cross-compile with the NDK (rustup target `aarch64-linux-android`,
`CARGO_TARGET_AARCH64_LINUX_ANDROID_LINKER` and `CC_aarch64_linux_android`
pointing at `aarch64-linux-android21-clang`), then `adb push` the binary and
inputs to `/data/local/tmp` and run them over adb. Measured results are in
`docs/evaluation/runs/2026-12-02-decima-pii-phase1a-android-m2101k7bg.md`
("Where the tokenizer cold load goes").

## Platform limitation

`hf_tokenizers 1.2.3` currently publishes native binaries for desktop targets;
Android/iOS are not supported by that package version. `flutter_onnxruntime`
supports mobile inference, but this probe does **not** establish a complete
mobile tokenizer+ONNX path. A real Android/iOS device is also required for the
Phase 1a latency, cold-load, and memory gate. No production integration should
start until those are resolved and measured.
