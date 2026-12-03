# Phase 1a — Dart tokenizer + ONNX parity on Linux (2026-12-02)

**Status: partial desktop feasibility result; Phase 1a is not passed.** The
physical-device portion cannot be measured here: `flutter devices` found only
Linux desktop and Chrome, `adb devices` was empty, and no Android emulators are
installed. No production code, package dependencies, or default model path were
changed.

## Setup

| Item | Value |
|---|---|
| Model | `amyrmahdy/decima-pii` v0.2.1, commit `75f73aa00bb09a6e74af679e8a1ad0cf27e7d585` |
| ONNX SHA-256 | `0b09f47226c8a10c785013d6a7f897493b8bb2e9654ba1c8e938b4fccf559ea0` |
| Tokenizer SHA-256 | `4379fe7f4a7af10b1ac15ffc8ae90f446f92082393699e9dd54b8c3b5ec0abad` |
| Flutter / Dart | 3.50.1 / 3.14.0 |
| Dart ONNX binding | `flutter_onnxruntime` 1.10.0 (ONNX Runtime 1.28.0) |
| Dart tokenizer | `hf_tokenizers` 1.2.3 (Rust `tokenizers` crate over FFI) |
| Python reference | Python 3.13, `onnxruntime` 1.28.0, `tokenizers` 0.23.3, NumPy 2.5.5 |
| Host | Fedora Linux 45, x86_64, Intel i5-1235U, 12 logical CPUs, 32 GiB RAM, glibc 2.44 |
| ONNX settings | CPU, intra-op 6 threads, inter-op 1 thread; max window 256, body 254, stride 192 |

ORT 1.28.0 was used for the parity reference because it matches the runtime
bundled by `flutter_onnxruntime` 1.10.0. Comparing the same Dart run with the
Phase 0 Python output from ORT 1.32.0 showed a few changed quantized BIO labels;
those are recorded separately below rather than hidden by changing the model or
gold data.

## Test set and exactness

- **104 scored inputs:** the existing 80-case holdout plus 24-case Arabic/Darija
  health corpus. Neither corpus nor its gold labels was changed.
- **5 supplemental, non-gold probes:** Arabic diacritics, Arabic-Indic digits,
  Arabizi, and two long English inputs (1,417 and 1,297 tokens) exercising
  overlapping windows. They add no evaluation gold labels.
- **109 total inputs, 122 ONNX windows;** longest input 1,417 tokens.

Against Python ORT 1.28.0, the Dart path matched exactly:

| Check | 104 scored inputs | 5 stress probes | Total |
|---|---:|---:|---:|
| Token IDs | 104/104 | 5/5 | **109/109** |
| Token offsets after byte → Python-codepoint comparison | 104/104 | 5/5 | **109/109** |
| Raw BIO tag sequence | 104/104 | 5/5 | **109/109** |
| Final `(start,end,label)` spans | 104/104 | 5/5 | **109/109** |

The Dart adapter maps the Rust tokenizer's UTF-8 byte offsets to Dart UTF-16
indices before building spans. Supplementary cases include Arabic diacritics,
Arabic-Indic digits, Arabizi, and window stitching. The Python v2.1 phone
backstop added no spans on these 109 inputs, so it did not alter this comparison.

### Runtime-version sensitivity

The Phase 0 reference used ONNX Runtime 1.32.0; the Flutter plugin currently
uses 1.28.0. Against the 1.32.0 output, tokenizer IDs and offsets still matched
all 104 scored cases, but three cases had a BIO-tag difference (`H-016`,
`H-020`, `H-075`). Only `H-020` changed the final span set: Dart/ORT 1.28.0
produced `NATIONAL_ID` `987654321`, while Python/ORT 1.32.0 produced none.
Thus final span/label exactness across those **different runtime versions** was
103/104 (99.04%). The supported binding-to-reference comparison on the same
runtime version was 104/104. The stress diacritic probe also had a decoded-span
difference across ORT 1.28 vs 1.32, but not against the matched 1.28 reference.
This is a runtime compatibility risk to retain in future release evidence.

## Linux timing and memory

One complete run with in-memory truncation-setting removal (not a preprocessed
file) reported:

| Measurement | Result | Desktop threshold |
|---|---:|---:|
| Cold load: read/adjust tokenizer + load tokenizer + create ONNX session | **1,426.8 ms** | <1,500 ms (passes narrowly on this host) |
| RSS after load | **635.4 MiB** | measure; no numeric cap specified |
| RSS after warm-up | **638.4 MiB** | measure |
| RSS after all 109 inputs | **653.4 MiB** | measure |
| Warm mean over 104 scored inputs | **24.9 ms/input** | — |
| Warm p95 over 104 scored inputs | **29.4 ms/input** | <100 ms (desktop only) |
| Warm maximum over 104 scored inputs | **33.8 ms/input** | — |
| 1,417-token case, 8 windows | **940.0 ms** | stress result; not within 100 ms |
| 1,297-token case, 7 windows | **814.9 ms** | stress result; not within 100 ms |

The normal-case desktop p95 is under target, but long multi-window inputs take
substantially longer. The cold-load result is close to the limit, and the RSS
is substantial. Neither should be extrapolated to a phone.

## Limitation discovered: tokenizer packaging

`hf_tokenizers 1.2.3` publishes native binaries for desktop targets; its official
hook explicitly refuses Android/iOS builds. **Manual Android source
cross-compilation is nevertheless reachable:** using the package's existing
`tokenizers_ffi` Rust crate, rustc 1.100.0 and NDK r28c, both
`aarch64-linux-android` and `x86_64-linux-android` built at API 21. Resulting
shared libraries were 4.2 MiB / 4.3 MiB and depended only on Android system
`libc.so` and `libdl.so`. This verifies the native crate can cross-compile; it
does **not** validate Flutter hook packaging or runtime execution.

The serialized Decima tokenizer has `truncation.max_length=256`, while
`decima_pii.py` disables tokenizer truncation and applies its own overlapping
windows. `hf_tokenizers` exposes no truncation-toggle API, so this probe clears
the root `truncation` setting in-memory. A production path needs to support this
without relying on this experimental JSON rewrite.

An API 36 x86_64 emulator image was available, but the emulator process exited
with SIGSEGV during startup under both default graphics and SwiftShader. No
Android app was installed or run. `flutter_onnxruntime` supports mobile ONNX
inference, but this probe does **not** establish a complete mobile
tokenizer+ONNX path. A real device is also required for the Phase 1a latency,
cold-load, and memory gate. No production integration should start until those
are resolved and measured.

## Decision

**Linux desktop feasibility: pass for exactness and normal-case latency against
the same ORT version.** The Android follow-up is now available in
[`phase1a-android-m2101k7bg.md`](2026-12-02-decima-pii-phase1a-android-m2101k7bg.md):
its profile-mode p95 meets target, but cold load fails badly and release-mode
launch/R8 remains unvalidated. **Overall Phase 1a remains not passed.** Do not
start Phase 1b, add `lib/sycore_guard_decima.dart`, or alter the default path on
these results alone.

Next: fix/measure cold loading and the release-mode Android path on the phone,
then repeat memory and cross-runtime parity checks after thermal stabilization.
Keep `PERSON_NAMED`/`DATE_OF_BIRTH` opt-in and model findings capped at `ask` if
Phase 1a later passes.

## Evidence and probe

- Dart per-case results: [`2026-12-02-decima-pii-phase1a-dart-linux.jsonl`](2026-12-02-decima-pii-phase1a-dart-linux.jsonl)
- Python ORT 1.28.0 references: [`2026-12-02-decima-pii-phase1a-python-ort128.jsonl`](2026-12-02-decima-pii-phase1a-python-ort128.jsonl)
- Isolated Linux-only probe source: [`tool/phase1a_probe`](../../../tool/phase1a_probe)
