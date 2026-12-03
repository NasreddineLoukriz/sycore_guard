# Phase 1a — Android device measurement (2026-12-02)

**Status: measured on a physical Android device; Phase 1a gate not passed.**
This is a Flutter **profile-mode** run, not a release-mode result. The app
completed all 109 cases and wrote per-case evidence, but the Flutter 3.50
release launch path on this device hit strict Android Intent verification, and
the profile VM-service connection was refused. Cold-load was over the gate in
the profile run, so Phase 1b must not start on this result.

## Device and probe setup

| Item | Value |
|---|---|
| Device | Xiaomi M2101K7BG (`rosemary`), MediaTek MT6785 |
| ABI | `arm64-v8a` |
| Android | Flutter reports Android 16 / API 36; build fingerprint identifies a LineageOS 23.2 `rosemary` image |
| RAM | 5.72 GB reported by `/proc/meminfo` |
| Model | Decima PII v0.2.1, commit `75f73aa00bb09a6e74af679e8a1ad0cf27e7d585` |
| ONNX SHA-256 | `0b09f47226c8a10c785013d6a7f897493b8bb2e9654ba1c8e938b4fccf559ea0` |
| Tokenizer SHA-256 | `4379fe7f4a7af10b1ac15ffc8ae90f446f92082393699e9dd54b8c3b5ec0abad` |
| Flutter / Dart | 3.50.1 / 3.14.0 |
| ONNX binding | `flutter_onnxruntime` 1.10.0, Android ONNX Runtime 1.28.0; CPU, 4 intra-op / 1 inter-op thread |
| Tokenizer binding | temporary local `hf_tokenizers` test fork; Android arm64 `.so` built with rustc 1.100.0 + NDK r28c at API 21 |
| Evaluation | 104 existing holdout + health cases and 5 non-gold stress probes; 122 windows total |

The published `hf_tokenizers` hook does not support Android. For this isolated
probe, the package's existing Rust FFI was cross-compiled for arm64 and a
**temporary local hook override** bundled that binary. The model was loaded
from the APK asset. No `sycore_guard` production code or dependency was changed.

The first release-mode run aborted in JNI because R8 renamed ONNX Runtime
methods (`OrtSession.run`); the plugin documents the required
`-keep class ai.onnxruntime.** { *; }` rule. After adding it to the probe, the
release launch initiated through the shell was rejected by Flutter 3.50's
stricter Android Intent verification. The recorded completed run therefore
uses Flutter **profile mode**. It is AOT, but it does not replace a validated
release-mode measurement.

## Exactness against Python ORT 1.28.0

| Check | 104 scored inputs | 5 stress inputs | Total |
|---|---:|---:|---:|
| Token IDs | 104/104 | 5/5 | **109/109** |
| Offsets after UTF-8 byte → UTF-16 conversion | 104/104 | 5/5 | **109/109** |
| Raw BIO tag sequence | 102/104 | 4/5 | 106/109 |
| Final `(start,end,label)` spans | **103/104 (99.04%)** | 4/5 | **107/109** |

The scored-set exact-span result is only just above 99% (one mismatch):

- `H-020`: Android produced no span; desktop Python ORT 1.28.0 produced
  `NATIONAL_ID` `987654321`. The Phase 0 desktop ORT 1.32.0 output also produced
  no span, indicating architecture/kernel sensitivity in this quantized model.
- `H-016`: BIO labels differ, but the final span set is unchanged.
- `P1-DIACRITICS`: Android splits `مَرْيَم` into `مَر` and `يَم`; this is a
  non-gold stress case and does not change scored-set metrics.

Tokenizer IDs and offsets remain exact even in those cases. Do not treat the
single H-020 difference as statistical evidence of general accuracy; the
corpus is small and the threshold margin is one case.

## Cold-load decomposition, latency, and memory

A complete bundled-asset startup measured **5,781 ms** (tokenizer processing
3,795 ms and ONNX session creation/extraction 1,827 ms). Because production
supplies weights from an installed path (A29), a later profile run used an
app-private model file and compact no-truncation tokenizer file prepared before
the cold-init timer. The cached run's 19.1 ms asset step only checked that
those files existed; separate first-copy runs observed ~2,006 ms to copy the
147.6 MB model and 273 ms to copy the prepared tokenizer. With 4 ONNX threads:

| Measurement | Cached/prepared profile run | Gate |
|---|---:|---:|
| Cached model/tokenizer file check (no copies in this run) | 19.1 ms | setup check only |
| Tokenizer load from prepared file | 3,189.7 ms | — |
| ONNX session create from installed model path | 1,806.3 ms | — |
| **Cold init (tokenizer + ONNX session)** | **4,996.1 ms** | <1,500 ms — **fail** |
| RSS after model/session load | 545.9 MiB | measure; no numeric cap defined |
| RSS after warm-up | 546.4 MiB | measure |
| RSS after all 109 inputs | 553.8 MiB | measure; not peak RSS |
| Warm mean over 104 scored inputs | 39.3 ms/input | — |
| Warm p95 over 104 scored inputs | **55.4 ms/input** | <100 ms — profile-only pass |
| Warm maximum over 104 scored inputs | 72.4 ms/input | — |
| 1,417-token / 8-window input | **3,366.9 ms** | long-input stress |
| 1,297-token / 7-window input | **2,924.8 ms** | long-input stress |

A one-thread comparison lowered ONNX session creation to 1,670.9 ms and total
cold init to 4,855.2 ms, but worsened scored-set p95 to 72.2 ms and long-window
latency; it does not solve the gate. The profile runs also reported inability
to attach the Flutter VM service on one pass, although the app completed and
wrote its per-case evidence. Android release-mode execution remains unverified.

The cached model-path run is the relevant cold-init result for host-supplied
weights: **4.996 s still fails** the <1.5 s target, with most time in tokenizer
initialization. The initial bundled startup is slower still. Long multi-window
inputs take multiple seconds; neither normal-case p95 nor RSS should be
extrapolated beyond this one phone and profile-mode harness.

## Where the tokenizer cold load goes

To separate tokenizer parsing from Dart/FFI overhead, the same `tokenizers`
0.20.4 crate and release profile that `hf_tokenizers` 1.2.3 wraps was
cross-compiled for `aarch64-linux-android` (NDK r28c, API 21) and run directly
on the phone CPU. Three rounds per input, fresh process each time
(`tool/phase1a_probe/rust_bench`):

| Input | Phone parse | Desktop parse |
|---|---:|---:|
| Published `tokenizer.json`, 34.4 MB, pretty-printed | 2,649–2,682 ms | 710–746 ms |
| Same content minified, 13.7 MB | 2,657–2,695 ms | 728–781 ms |
| Vocab intact, merges cut to 1,000 (4.5 MB) | 729–733 ms | 205–244 ms |

On the phone the file read and JSON whitespace cost essentially nothing;
**~1.93 s is building the 580,604-entry BPE merge table** and ~0.73 s the
256,000-entry vocabulary. Minifying the tokenizer file is not an optimization on
either target; an earlier desktop sample suggesting a 23% gain did not reproduce
and is discarded.

Two synthetic pre-resolved formats measure what a non-JSON loader could reach:

| Format (same binary input) | Phone build | Desktop build |
|---|---:|---:|
| Lower bound: vocab strings + resolved id pairs, runtime maps only | 185–220 ms | 39–47 ms |
| Prototype through public `BpeBuilder` (clones 1.16 M merge strings, resolves ids) | 1,174–1,206 ms | 245–272 ms |

Even the lower bound (**0.2 s**) plus the measured ONNX session (1,671–1,806 ms)
is **≈1.9 s**, above the 1,500 ms gate. The realistic public-API prototype
(1.2 s + session) is ≈2.9 s. So no tokenizer serialization change — including a
native fork with an id-based constructor — can bring this model under 1.5 s on
this device; the ONNX session alone already exceeds the budget.

Session-option variants on Linux desktop with the same `flutter_onnxruntime`
1.10.0 wrapper and model, one fresh process per run, were 593 ms (4 intra /
1 inter), 517 ms with `session.disable_prepacking=1`, and 418 ms at 1/1. These
mirror the small Android differences (1,806 → 1,671 ms at one thread) and do not
change the verdict.

## Execution providers (XNNPACK / NNAPI)

The last untested lever was the ONNX execution provider. A minimal profile-mode
app bundled the same model, copied it once to app storage (2,274 ms, outside the
timer), and created one session per provider with a 1×256 token input, one warm-up
and five timed runs:

| Providers | Session create | Inference mean, 256 tokens |
|---|---:|---:|
| CPU, 4 intra / 1 inter | 1,549 ms | 382 ms |
| CPU, `session.disable_prepacking=1` | 1,399 ms | 725 ms |
| XNNPACK → CPU | 1,587 ms | 388 ms |
| NNAPI → CPU | 1,644 ms | 396 ms |

Neither provider reduced session construction, and neither improved inference;
both added a small overhead, consistent with the int8 dynamically-quantized graph
falling back to CPU. Disabling prepacking saved 150 ms at session creation but
nearly doubled per-inference latency. The 382 ms figure is a full 256-token
window, not the per-case warm p95 (55.4 ms). EP output parity was not validated
because no provider was competitive.

Even taking the cheapest measured session (1,399 ms) plus the tokenizer floor
(~0.2 s) and the unavoidable setup copy (0.2 s) gives **≈1.8 s**, so the
<1,500 ms cold-init gate cannot be passed on this device with this 147.6 MB int8
model. Every optimization lever available to the app has now been measured.

## `flutter_onnxruntime` package review

The installed and current pub.dev release is **1.10.0**, wrapping ONNX Runtime
1.28.0. Its source exposes no session preload, persistent session cache,
zero-copy asset reader, or cold-load shortcut:

- `OnnxRuntime.createSession(path)` calls the platform channel, which on
  Android creates a fresh `OrtEnvironment.createSession(path, options)`.
- `createSessionFromAsset` extracts the asset into the temporary directory on
  first use, then reuses that file on later uses. That copy is avoided when the
  host already supplies a stable model path (A29), which the cached run measured.
- `OrtSessionOptions` exposes thread counts, execution providers, CPU arena,
  and pass-through `sessionConfigs`; graph optimization level and a model-load
  cache are not exposed by this Dart API.
- Changelog 1.10.0's background-thread change applies to Windows/Linux. Android
  inference has used a background TaskQueue since 1.7.0; this avoids blocking
  Flutter's UI thread but does not reduce session construction time.

Thus the measured **tokenizer parse (≈3.19 s)** is the largest component; the
plugin's path-vs-asset choice saves only the asset-copy portion. A one-thread
session experiment reduced ONNX creation by about 135 ms but increased p95, and
still left total cold init above 4.8 s. More thread tuning in this wrapper is
unlikely to meet the 1.5 s cold gate. Further work must address tokenizer/model
initialization itself (or remain blocked); do not change the threshold.

## Decision

**Performance gate re-scoped by the owner (A43); full Phase 1a still not closed.**
Tokenizer byte offsets work on this Android arm64 device in the experimental
package fork, and standard warm p95 is under 100 ms in profile mode. The measured
**4,996 ms cold init is now accepted** (limit: 6,000 ms) on the condition that the
model path is opt-in, initializes in the background, never blocks a request, and
never lifts a decision above `ask`. Device floor: 64-bit, ≥6 GB RAM. The old
<1,500 ms critical-path target is retired as a gate and kept only as a recorded
measurement.

This acceptance does not make the model shippable yet. Remaining blockers:

1. **Mobile tokenizer packaging.** Published `hf_tokenizers` 1.2.3 refuses
   Android/iOS; every number here came from a local fork with a manually
   cross-compiled arm64 `.so`. Shipping needs a maintained fork with CI
   prebuilts, or an upstream mobile hook.
2. **Release mode.** R8 keep rules for ONNX are known, but release-mode launch and
   the full pipeline have not been validated.
3. **Peak RSS.** 546–554 MiB is a sampled RSS, not a peak; measure before any
   default enablement.
4. **Value over rules (`A40` stays ✎).** Nothing yet shows the model adds enough
   over the rules path to justify 148 MB and ~600 MiB; that needs the independent
   ~200-case set.

Do not start Phase 1b, add `lib/sycore_guard_decima.dart`, or change the default
path until the packaging, release, and RSS items are closed.

Next work, if approved: (1) choose the Android tokenizer packaging path; (2)
validate release mode and R8; (3) measure peak RSS after thermal stabilization;
(4) measure model-vs-rules coverage on the independent set before deciding
whether the model earns its size.

## Evidence

- Per-case Android output: [`2026-12-02-decima-pii-phase1a-android-m2101k7bg.jsonl`](2026-12-02-decima-pii-phase1a-android-m2101k7bg.jsonl)
- Execution-provider probe output: [`2026-12-03-decima-pii-phase1a-android-eps.json`](2026-12-03-decima-pii-phase1a-android-eps.json)
- Python ORT 1.28.0 reference: [`2026-12-02-decima-pii-phase1a-python-ort128.jsonl`](2026-12-02-decima-pii-phase1a-python-ort128.jsonl)
- Desktop comparison: [`2026-12-02-decima-pii-phase1a-linux.md`](2026-12-02-decima-pii-phase1a-linux.md)
- Second device class (flagship): [`2026-12-03-decima-pii-phase1a-android-s24ultra.md`](2026-12-03-decima-pii-phase1a-android-s24ultra.md)
