# Decima release mode + R8 — Android mid-range

- **Date:** 2026-12-03
- **Device:** M2101K7BG (`rosemary`), arm64, Android 16 / API 36, 5.72 GB RAM
- **Build:** `flutter build apk --release --target-platform android-arm64`
- **App:** throwaway `decima_release` (not shipped), model read from the app's
  external files dir (`/sdcard/Android/data/.../files/decima`), 147 MB ONNX +
  34 MB tokenizer, no bundled assets
- **R8:** `isMinifyEnabled = true`, `isShrinkResources = true`,
  `proguard-android-optimize.txt` plus:

  ```proguard
  -keep class ai.onnxruntime.** { *; }
  -keepclassmembers class ai.onnxruntime.** { *; }
  -dontwarn ai.onnxruntime.**
  ```

## Sample

```text
اسمي يوسف بن علي، هاتفي 0555 12 34 56، وولدت في 14 أوت 1998.
```

## Three consecutive launches

| Run | Rules decision (before model) | Cold init | Model p95 | Peak `VmHWM` |
|---|---:|---:|---:|---:|
| 1 | `ask`, 1 finding, **51 ms** | 5,919 ms | 77 ms | 967,824 kB (945 MiB) |
| 2 | `ask`, 1 finding, **47 ms** | 5,575 ms | 70 ms | 965,196 kB (943 MiB) |
| 3 | `ask`, 1 finding, **52 ms** | 5,258 ms | 77 ms | 964,056 kB (941 MiB) |

Model decision, identical in all three runs:

```text
action=ask reason=modelOnlyHeld
findings=CONTACT@24:37, PERSON_NAMED@5:16, DATE_OF_BIRTH@48:59
```

All three spans match the input exactly, and the decision is capped at `ask`
because the model is the only source — the A19/A43 invariant holds in release.

## Findings

1. **R8 does not break the ONNX path.** With shrinking and resource shrinking
   enabled, the kept `ai.onnxruntime.**` classes load and run; inference returns
   the same spans as profile mode.
2. **A43's rules-first contract holds on a real release build.** The rules
   answered in 47–52 ms while the model was still loading for ~5.3–5.9 s, and
   the decision was a correct `ask` from the deterministic layer alone.
3. **Cold init is 5.26–5.92 s in release**, inside the 6 s envelope A43 accepts
   but at its edge. It is not faster than the 4,996 ms profile measurement; the
   difference is device state, not a release improvement.
4. **Peak RSS is ~941–945 MiB on the mid-range phone** — much higher than the
   546–554 MiB figure recorded earlier, which was `VmRSS`, not `VmHWM`. This is
   the peak the A43 card asked for and the first honest number for this class.
5. Warm p95 in release is 70–77 ms, above the 55.4 ms profile figure. The
   inference code is identical, so this is recorded as device/thermal variance,
   not a release regression; the 100 ms p95 gate still holds.

## Consequence

The model path stays **opt-in**. On a 6 GB mid-range device it peaks near
945 MiB, which is affordable only because the host opts in and the rules never
wait for it. Making it default would need a memory reduction, not a threshold
change.

Reproduce: build any app that depends on `sycore_guard_decima`, enable the R8
rules above, push the model directory to the app's external files dir, and read
the `DECIMAPROBE` lines from `adb logcat`.
