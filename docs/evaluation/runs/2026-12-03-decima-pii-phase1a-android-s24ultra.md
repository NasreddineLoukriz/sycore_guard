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

## What this changes

- Confirms `A43` (background warm-up) is the right default for both classes: a
  flagship still needs ~1.7 s before the model is ready, while rules answer
  immediately.
- Does **not** fix the Android tokenizer packaging blocker; the published
  `hf_tokenizers` still refuses mobile, and this run used the same experimental
  fork only for the model copy path (tokenizer timings come from the Rust bench).
- Accuracy parity on this device is **not** validated. `H-020` and the diacritics
  case already differ across CPU targets; claiming 103/104 here without a full
  109-case run would be an unmeasured claim.
- QNN/NPU acceleration is not available through the current dependency; it would
  require a different ORT artifact and a separate decision.
- Peak memory for the model path is now measured on a flagship: 553 MiB
  `VmHWM`. The mid-range figure (546–554 MiB sampled RSS) is still not a peak,
  so `A43`'s peak-RSS condition is only half closed.

## Evidence

- Execution-provider raw output: [`2026-12-03-decima-pii-phase1a-android-s24ultra-eps.json`](2026-12-03-decima-pii-phase1a-android-s24ultra-eps.json)
- Mid-range device: [`2026-12-02-decima-pii-phase1a-android-m2101k7bg.md`](2026-12-02-decima-pii-phase1a-android-m2101k7bg.md)
- Tokenizer bench source: [`tool/phase1a_probe/rust_bench`](../../../tool/phase1a_probe/rust_bench)
