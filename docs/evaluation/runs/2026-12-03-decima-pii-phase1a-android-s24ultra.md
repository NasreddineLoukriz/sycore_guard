# Decima PII — Phase 1a on Samsung Galaxy S24 Ultra (SM-S928B)

**Date:** 2026-12-03
**Device:** SM-S928B, Snapdragon 8 Gen 3 (`SM8650`, QTI), arm64,
Android 17 / API 37, 11.35 GB RAM (`MemTotal` 11,350,572 kB).
**Mode:** profile, USB debugging, model pre-copied to app storage.
**Purpose:** second device class. Same probes as the M2101K7BG report; no SDK
change and no default path.

## Tokenizer load (isolated Rust bench)

Same `tokenizers` 0.20.4 release build, run directly on the device CPU, three
rounds per input, fresh process each time (`tool/phase1a_probe/rust_bench`):

| Input | S24 Ultra | M2101K7BG | Desktop |
|---|---:|---:|---:|
| Published `tokenizer.json`, 34.4 MB | 1,101–1,185 ms | 2,649–2,682 ms | 710–746 ms |
| Minified, 13.7 MB | 1,091–1,175 ms | 2,657–2,695 ms | 728–781 ms |
| Vocab intact, merges cut to 1,000 | 222–234 ms | 729–733 ms | 205–244 ms |
| Pre-resolved floor (runtime maps only) | 83–91 ms | 185–220 ms | 39–47 ms |
| Public-`BpeBuilder` prototype | 433–444 ms | 1,174–1,206 ms | 245–272 ms |

The shape of the cost is identical: ~0.88 s building the 580,604-entry merge
table and ~0.22 s the 256,000-entry vocabulary, and minifying the file changes
nothing. A flagship is ~2.4× faster than the M2101K7BG on this workload, not 10×.

## ONNX session and inference

| Providers | Session create | 256-token inference (mean of 5) |
|---|---:|---:|
| CPU, 4 intra / 1 inter | 614–682 ms | 87–89 ms |
| CPU, `session.disable_prepacking=1` | 490–508 ms | 162–174 ms |
| XNNPACK → CPU | 519–557 ms | 90–92 ms |
| NNAPI → CPU | 510–563 ms | 90–92 ms |
| QNN → CPU | **rejected**: "QNN execution provider is not supported in this build" | — |

QNN is unavailable because `flutter_onnxruntime` 1.10.0 depends on the plain
`com.microsoft.onnxruntime:onnxruntime-android:1.28.0` artifact, which does not
bundle the Qualcomm provider. XNNPACK and NNAPI again do not improve on CPU.
The one-time model copy to app storage took 887 ms.

**Memory.** Kernel `VmHWM` (peak resident set) after the full run was
**552.6 MiB** and **553.1 MiB** in two repeats; end-of-run RSS was 365 MiB. This
is the peak of the model path (four sessions created and closed in sequence,
plus one 256-token inference each), not of the whole app UI, and not a
long-session peak.

## Accuracy parity (109 cases)

The full Dart probe was then run on the phone with the same Python/ORT 1.28.0
reference JSONL used for the M2101K7BG run: profile mode, model copied to app
storage, the root truncation workaround, and 256-token windows with stride 192.
Three repeat runs:

| Check | Result |
|---|---:|
| Token IDs vs Python | 109/109 |
| UTF-16 offsets vs Python | 109/109 |
| Exact span+label sets | 107/109 (98.17%) |
| Normal set only (104 cases) | 103/104 (99.04%) |
| Warm p95 | 15.4–22.4 ms |
| Warm mean | 22.5–24.7 ms |
| Probe cold load | 1,999–2,260 ms |
| Probe peak RSS (`VmHWM`) | 714–759 MiB |

The two failures are the same as on the mid-range phone and are model-level, not
device-level:

- `H-020` (`رقم الهوية للتجربة 987654321.`): expected `NATIONAL_ID` 19–28,
  produced no finding.
- `P1-DIACRITICS` (`أُخْتِي مَرْيَم تَأْخُذ دَوَاء السُّكَرِيّ.`): expected
  `PERSON_NAME` 8–15, produced two spans, 8–11 and 12–15.

For all 109 cases the final `(start, end, label)` findings were **identical** to
the M2101K7BG run, and the three runs on this phone were identical. One
difference exists in raw per-token tags: `H-016` matched the Python label
sequence here but not on the M2101K7BG, while its final spans matched on both.
So quantized kernels can move token-level tags without moving spans; span
parity still has to be measured per device, but there is no new device-specific
span failure.

Memory caveat: the 714–759 MiB peak includes this probe's own copies of the
34 MB tokenizer JSON (source string, patched string and UTF-8 bytes) and the
one-time asset copy. The execution-provider probe, which read a pre-copied model
and loaded no tokenizer, peaked at 553 MiB. Neither is a production-path peak.

## Cold-init arithmetic

Model already on disk, package as published today (JSON tokenizer):

| Component | S24 Ultra | M2101K7BG |
|---|---:|---:|
| Tokenizer (JSON parse) | 1,101 ms | 3,190 ms |
| ONNX session | 614–682 ms | 1,806 ms |
| **Cold init** | **≈1.72–1.79 s** | **4,996 ms** |

With the pre-resolved tokenizer prototype (public `BpeBuilder`, still needs a
native fork to ship) the S24 would be ≈0.44 + 0.61 = **≈1.05 s**, i.e. the retired
<1.5 s target becomes reachable on flagships — but not with any currently
shippable package. The mid-range device would be ≈1.2 + 1.8 = 3.0 s in the same
configuration, still above 1.5 s.

The end-to-end probe measured 2.0–2.3 s rather than 1.72 s. The difference is the
Dart-side work around the isolated numbers: reading the 34 MB JSON as a Dart
string, applying the truncation workaround, and encoding it back to bytes before
`Tokenizer.fromBytes`. That workaround is a probe requirement, not a production
design.

## What this changes

- Confirms `A43` (background warm-up) is the right default for both classes: a
  flagship still needs ~1.7 s before the model is ready, while rules answer
  immediately.
- Does **not** fix the Android tokenizer packaging blocker; the published
  `hf_tokenizers` still refuses mobile, and this run used a local fork of the
  package with the manually cross-compiled arm64 `.so`.
- Accuracy parity is now measured on this device: 107/109 exact span+label sets
  and 103/104 on the normal set, with the same two failures as the mid-range
  phone. Final findings were identical across the two devices on every case.
  The known `H-020` and diacritics failures are model/reference issues, not
  device-specific regressions.
- QNN/NPU acceleration is not available through the current dependency; it would
  require a different ORT artifact and a separate decision.
- Peak memory is measured in two different harnesses: 553 MiB for the bare model
  path and 714–759 MiB for the full tokenizer+parity probe. Neither isolates a
  production path, and the mid-range figure (546–554 MiB sampled RSS) is still
  not a peak, so `A43`'s peak-RSS condition is only partly closed.

## Evidence

- Per-case parity output: [`2026-12-03-decima-pii-phase1a-android-s24ultra.jsonl`](2026-12-03-decima-pii-phase1a-android-s24ultra.jsonl)
- Run summary: [`2026-12-03-decima-pii-phase1a-android-s24ultra-summary.json`](2026-12-03-decima-pii-phase1a-android-s24ultra-summary.json)
- Execution-provider raw output: [`2026-12-03-decima-pii-phase1a-android-s24ultra-eps.json`](2026-12-03-decima-pii-phase1a-android-s24ultra-eps.json)
- Python reference: [`2026-12-02-decima-pii-phase1a-python-ort128.jsonl`](2026-12-02-decima-pii-phase1a-python-ort128.jsonl)
- Mid-range device: [`2026-12-02-decima-pii-phase1a-android-m2101k7bg.md`](2026-12-02-decima-pii-phase1a-android-m2101k7bg.md)
- Tokenizer bench source: [`tool/phase1a_probe/rust_bench`](../../../tool/phase1a_probe/rust_bench)
- Android parity harness: [`tool/phase1a_probe/android_probe`](../../../tool/phase1a_probe/android_probe)
