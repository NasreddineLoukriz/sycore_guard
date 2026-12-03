# Changelog

All notable changes to `sycore_guard` are recorded here.
The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and the project uses [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

The full release roadmap lives in
[`docs/07-خطة-الإصلاحات-والإصدارات.md`](docs/07-خطة-الإصلاحات-والإصدارات.md).

## [Unreleased]

### Added
- None yet.

## [0.5.0] - 2026-12-03

### Added

- **Opt-in Decima PII model package (`packages/sycore_guard_decima`)**: a
  separate package that plugs the on-device Decima model into the existing
  `Classifier` seam. It adds `flutter_onnxruntime` and the `hf_tokenizers` fork;
  the core package keeps **no** model, ONNX or tokenizer dependency.
  - `DecimaWarmUp` starts loading in the background and exposes a classifier
    that answers from the rules until the model is ready (A43). A check before
    readiness never waits, blocks or fails closed.
  - Model findings use `FindingSource.model`, so the arbiter caps an
    unconfirmed detection at `ask`; formal invariants still block.
  - Load and inference failures are caught and leave the rules in charge.
  - `DecimaModel` implements UTF-8→UTF-16 offsets, overlapping windows
    (256/192) with the same central-token vote as the parity probe, and the
    decoder filters validated against the 109-case Python reference
    (109/109 exact spans).
  - Android R8 keep rules for `ai.onnxruntime.**` are documented in the package
    README and were verified with minification and resource shrinking enabled.

### Changed

- **Verified Android tokenizer packaging (A44)**: the `hf_tokenizers` fork
  (`NasreddineLoukriz/tokenizers`, tag `v0.5.1`) now publishes
  `libtokenizers_ffi-android-arm64.so` (NDK r28c, API 21, SHA-256
  `ed1de784…812d26`) alongside the four desktop assets. A throwaway Flutter app
  depending on the fork built `--profile --target-platform android-arm64` with
  no local Rust/NDK setup; the APK bundled `lib/arm64-v8a/libtokenizers_ffi.so`
  and a 34.4 MB `tokenizer.json` loaded and encoded Arabic text on an
  M2101K7BG (Android 16, API 36) in 2.9 s. The fork also refuses to fall back
  to a host `cargo build` for Android, which would have bundled a Linux `.so`.
  The dependency is **not** added to the core package: only the opt-in
  `sycore_guard_decima` package depends on it.

### Measured

- **A40 value over rules (provisional corpus)**: 201 templated cases across
  Arabic, French and English. Rules-only recall was **33.7%** (66/196 spans,
  0 false positives); rules + Decima reached **97.4%** (191/196, 190 exact,
  **0 new false positives**). The gain is concentrated where the deterministic
  layer has no detector: names 0→95.8%, dates of birth 0→100%, national IDs
  0→100%, IP addresses 0→100%, addresses 65.8→94.7%. Five misses are recorded,
  not tuned. The corpus is **provisional**: its gold spans are known by
  construction but have not been reviewed by the owner. See
  [`docs/evaluation/runs/2026-12-03-decima-value-a40.md`](docs/evaluation/runs/2026-12-03-decima-value-a40.md).
- **Release mode + R8 on M2101K7BG**: three launches, minification and resource
  shrinking on. Rules answered in 47–52 ms before the model was ready; cold
  init was 5,258–5,919 ms; warm p95 was 70–77 ms; peak `VmHWM` was
  941–945 MiB. The model decision was `ask` (`modelOnlyHeld`) with all three
  spans exact. See
  [`docs/evaluation/runs/2026-12-03-decima-release-mode-android.md`](docs/evaluation/runs/2026-12-03-decima-release-mode-android.md).

## [0.4.1] - 2026-12-03

### Added

- **Decima Phase 1a second device class (Galaxy S24 Ultra)**: repeated the same
  probes on SM-S928B (Snapdragon 8 Gen 3, Android 17, 11.35 GB RAM). JSON
  tokenizer load was 1,101–1,185 ms and session creation 614–682 ms, so cold
  init is **≈1.72 s** (vs 4,996 ms on the mid-range phone): flagships are ~2.4×
  faster, not 10×. XNNPACK (519–557 ms / 90–92 ms inference) and NNAPI
  (510–563 ms / 90–92 ms) again did not beat CPU (614–682 ms / 87–89 ms); QNN
  was rejected because the plain `onnxruntime-android` artifact has no Qualcomm
  provider. The full 109-case parity run gave 109/109 token IDs and offsets,
  107/109 exact span+label sets (103/104 on the normal set), with the same
  `H-020` and `P1-DIACRITICS` failures as the mid-range phone; final findings
  were identical across both devices on every case. Warm p95 was 15.4–22.4 ms.
  Peak `VmHWM` was 553 MiB for the bare model path and 714–759 MiB for the
  full tokenizer probe. This confirms `A43`'s background warm-up for both
  classes and does not change the default path. See
  [`docs/evaluation/runs/2026-12-03-decima-pii-phase1a-android-s24ultra.md`](docs/evaluation/runs/2026-12-03-decima-pii-phase1a-android-s24ultra.md).
- **Decima Phase 1a feasibility measurement (Linux + Android profile)**: Dart
  token IDs and offsets matched Python/ORT 1.28.0 on all 109 test/stress inputs.
  Linux scored-set p95 was 29.4 ms; the physical M2101K7BG Android phone scored
  103/104 exact spans (99.04%) with p95 55.4 ms. After model/tokenizer
  preparation, cold init was 4,996 ms (tokenizer 3,190 ms + ONNX session
  1,806 ms) against the <1.5 s target. On-device isolation showed 2.65 s of the
  tokenizer time is parsing JSON, 1.93 s of it building the 580,604-entry merge
  table; minifying the file changed nothing, and even a synthetic pre-resolved
  format (0.2 s floor) plus the ONNX session exceeds the retired 1.5 s
  critical-path target. XNNPACK (session 1.59 s, inference 388 ms) and NNAPI
  (1.64 s, 396 ms) were no better than CPU 4-thread (1.55 s, 382 ms). Long
  1,417-token input took 3,367 ms across eight windows. Under decision **A43**
  the owner accepts the measured 4,996 ms cold init for an **opt-in,
  background-initialized** model path that never blocks (≤6 s, 64-bit,
  ≥6 GB RAM); the <1.5 s critical-path gate is retired as a target and kept as
  a measurement. Phase 1a remains open on Android tokenizer packaging,
  release-mode validation, and peak RSS, and there is still no
  production/default path change. Reproducer: `tool/phase1a_probe/rust_bench`. See
  [`docs/evaluation/runs/2026-12-02-decima-pii-phase1a-linux.md`](docs/evaluation/runs/2026-12-02-decima-pii-phase1a-linux.md) and
  [`docs/evaluation/runs/2026-12-02-decima-pii-phase1a-android-m2101k7bg.md`](docs/evaluation/runs/2026-12-02-decima-pii-phase1a-android-m2101k7bg.md).

## [0.4.0] - 2026-12-02

### Added

- **Behavior-defining pipeline diagram**
  ([`docs/diagrams/guard-pipeline.drawio`](docs/diagrams/guard-pipeline.drawio)):
  five editable draw.io pages covering the egress pipeline, the eight arbiter
  rules, the structured model path and its measured gate, the category/action
  contract, and the end-to-end host/cloud cycle. It is a normative spec for
  v0.3.0: implemented, experimental, and unimplemented paths are marked
  separately (A17.6/A17.8 and the missing ingress `reasonCode` are declared as
  gaps, not as working behavior). A synchronization test
  (`test/docs/behavior_diagram_test.dart`) fails when the diagram and the
  `GuardAction`/`GuardReason` enums, rule list, or page list drift apart. No
  runtime behavior changed.

- **Arabic / Algerian-Darija health lexicon**: added `ضغط`, `سكر`, `زكام`,
  `سعال`, `كوليسترول`, `قلب`, `ضيق التنفس`, `لاطونسيو` to the deterministic
  health rules. Measured on a new 24-case corpus: **recall 60% → 100%**,
  precision stays 100% (15/25 → 25/25). All terms are T2 `ask`, never a block,
  because several are ambiguous outside a medical context. See
  [`docs/evaluation/HEALTH_ARABIC.md`](docs/evaluation/HEALTH_ARABIC.md) and
  `test/evaluation/health_arabic_rules_test.dart`.

- **Held-out model comparison (gemma3-1b vs Qwen3-0.6B, with/without
  `jsonSchema`)**: five configurations on the 80-case held-out set, raw JSONL +
  Markdown in
  [`docs/evaluation/runs/2026-12-01-model-comparison-v030.md`](docs/evaluation/runs/2026-12-01-model-comparison-v030.md).
  The model gate is still not passed (best recall 27.4%, fail-closed 57.5%);
  the model stays experimental and off by default.

- **decima-pii v0.2.1 Phase 0 measurement** on the same 80 + 24 cases:
  10 labels (no HEALTH/CREDENTIAL/SELF_HARM), 23/9/39 model-only
  (P 71.9%, R 37.1%), 0 fail-closed, 6.83 ms/call warm, 839 ms cold load,
  +304 MB RSS. Merged rules-first, it adds **15 spans** (13 bare names + 2
  dates of birth), costs **one** extra `ask` (Luhn-invalid card), and does not
  help `LOCATION` (0/14) or health. The official v0.3.0 gate is not passed, so
  nothing enters the default path. See
  [`docs/evaluation/runs/2026-12-02-decima-pii-phase0.md`](docs/evaluation/runs/2026-12-02-decima-pii-phase0.md).

- **French health terms + Latin-script street addresses + kinship-to-T3
  promotion by health (v0.4.0-rc)**: `_healthFrench` adds `asthme`,
  `dépression` (accents included); `_addressEn`/`_addressFr` cover
  `Maple Street`, `Oak Avenue`, `Rue des Oliviers`, `Avenue de la Gare`,
  `Willow Lane`, `Cedar Crescent`, `Rue des Lilas`; and a kinship term tied to
  a health disclosure about someone else now yields `PERSON_NAMED`/T3 while a
  first-person marker before the health term keeps it `PERSON_GENERIC`/T4.
  Measured before/after with zero new false positives: holdout ALL 54/0/22 →
  61/0/15 (P 100%, R 71.1% → 80.3%), A36 LOCATION 10/3/0 → 13/0/0, health
  25/25 unchanged. See
  [`docs/evaluation/HOLDOUT.md`](docs/evaluation/HOLDOUT.md) and
  [`docs/evaluation/A36.md`](docs/evaluation/A36.md).

- **Detection-coverage (any-source) section in the A36 report**: the evaluator
  now also prints per-category and `ALL` metrics that score every actionable
  gold span against every actionable span any source produced, deduplicated
  the way `Pseudonymizer._merge` does. This is the number a user experiences
  when a rule absorbs a model-labelled span; the source-strict
  `Source/category` table is unchanged.

### Changed

- Model guidance correction: the v0.3.0 `F1=79.3%` figure was measured with a
  **3-category prompt and case-level scoring**, not with the SDK's actual
  13-category schema prompt and span-exact evaluation. On the SDK path the
  measured recall is 8.1% (gemma3-1b + `jsonSchema`) and 24.2% (gemma3-1b,
  short prompt, no schema block). The figure must not be quoted as the SDK's
  accuracy. No threshold or gold label was changed.

### Fixed

- Arabic health disclosures that use Darija words outside the original lexicon
  (for example `راني نشرب دوا تاع السكر ولاطونسيو كل يوم`) are now detected as
  T2 `ask` instead of being missed.

## [0.3.0] - 2026-12-01

### Added

- **Multilingual prompt optimization**: Replaced long, complex prompt with
  single-example, balanced instruction. Measured on `gemma3-1b-int4` with 30
  multilingual sentences (5 languages): **F1=79.3%**, precision 69.7%, recall
  92.0%, hallucination rate 0.0%. See
  [`docs/evaluation/PROMPT_OPTIMIZATION_v0.3.0.md`](docs/evaluation/PROMPT_OPTIMIZATION_v0.3.0.md)
  for full methodology and results. Example is now Arabic-first, universally
  clear, and faster (~5.4 s instead of 7-10 s with verbose instructions).

- Held-out evaluation corpus (`test/fixtures/holdout-evaluation.jsonl`): 80 new,
  curated cases disjoint from A36, with `formal`/`soft`/`model` gold labels.

- Held-out baseline measurements: Rules-only baseline established, first real
  model baseline measured at **0 of 62 model spans** (66 calls, 0 fail-closed,
  4.0 s/call mean). See
  [`docs/evaluation/HOLDOUT.md`](docs/evaluation/HOLDOUT.md) for full results.

- Prompt-variant experiments on held-out set (6 variants, 480 calls): all scored
  0/62 recall, including no-json-schema run. Diagnostic confirmed model **is**
  capable of extraction with short prompt + example + `Output:`. Full report in
  [`evaluation/runs`](docs/evaluation/runs).

### Changed

- `StructuredLlmClassifier.instruction` getter: replaced verbose multi-rule
  prompt with single-example format (Arabic example generalizes to 5 languages).

- `EdgeAiStructuredClassifier` gains `useJsonSchema` (default `true`) and
  `instructionOverride`; `StructuredLlmClassifier` gains `instructionOverride`.
  Both additive, backward-compatible.

### Known Limitations

- Model recall remains at **0%** on A36 corpus and held-out set with current
  prompt. Despite measured capability in CLI diagnostics, the JSON schema and
  intent requirement may be suppressing extraction. Further investigation required
  before model stage can gate retrieval (v0.4.0+).

- Prompt optimization measured on `gemma3-1b-int4`. Behavior on the installer's
  default 613 MB model file not yet validated.

## [0.2.0] - 2026-12-01

### Fixed

- IBAN detection: a valid IBAN followed by lowercase words is no longer
  swallowed by the case-insensitive greedy pattern; lowercase compact IBANs
  are still recognised.
- Formal span overlap: a phone-shaped run inside an IBAN, card, SSN, e-mail or
  credential is no longer reported as `CONTACT`.
- `ID_DOC`: a number appended to an ID keyword without `is`/`هي`
  (`رقم الهوية التجريبي 123456789`) is now captured as the document value.
- `CREDENTIAL`: values keep a trailing `!`; the French `code secret … est …`
  form is recognised.
- `PERSON_NAMED`: an English kinship term no longer extends over a lowercase
  verb (`My brother smokes` → `My brother`).
- `HEALTH`: health words used in a discussion/class/book context are not
  treated as a personal disclosure, while `my diabetes` still is.
- `LOCATION`: a generic destination after a motion verb (`نروح للجامعة`) is
  no longer a location on its own.

### Changed

- A36 rules-only baseline improved from 5 `CONTACT` FP, 25% `CREDENTIAL`
  recall and 4 HEALTH/LOCATION FP to 100% precision and recall on the same
  125 cases with unchanged gold labels. This is an in-corpus fit; held-out
  generalisation is still required before the model gate.

### Tests

- 226 tests (up from 211), including one regression per v0.2.0 defect.

## [0.1.1] - 2026-12-01

### Added

- `CHANGELOG.md` and the release roadmap
  (`docs/07-خطة-الإصلاحات-والإصدارات.md`).
- Deterministic release protocol (`docs/08-بروتوكول-الإصدارات.md`),
  `tool/release_check.sh`, and `AGENTS.md`, so any agent follows the same
  tracking and tagging rules.

### Fixed

- `README.md` documentation links now point to `docs/` and use the real
  `03-السياسة-والبيانات.md` filename.
- Test count corrected from 212 to 211.

## [0.1.0] - 2026-11-30

### Added

- Standalone `sycore_guard` Dart/Flutter package with an engine-agnostic guard.
- Structured LLM extraction (`StructuredLlmClassifier`), `QuoteVerifier`
  grounding, and the policy arbiter.
- `EdgeAiStructuredClassifier` with `ResponseFormat.jsonSchema` and a
  schema-in-prompt fallback that uses the same verifier.
- `GuardModelInstaller` for the pinned Qwen3-0.6B `.litertlm` weights.
- `OnDeviceGuard.fromChat()` for hosts that already own the session.
- Prompt-injection patterns for Arabic and English; `javascript:` URL detection.
- Algerian-dialect soft rules (kinship, health, self-harm with negation), plus
  Darija possessive handling in the credential value match.
- A36 evaluation corpus (125 cases), rules-only baseline, and a real
  Qwen3-0.6B run: **0 of 69** gold model spans, 0 false positives, 0
  fail-closed.
- Six design documents under `docs/`.

### Changed

- Formal checks remain the effective detector; the model stage is measured but
  not yet useful as a contextual detector.
- Test suite: 211 passing tests.

### Known limitations

- The model returns valid JSON with an empty `findings` array for every A36
  case (silent retrieval failure). It prefers completing the schema over
  extracting spans.
- A36 gold labels have not been reviewed by an independent native speaker.
- The installer's default 613,722,264-byte model file has not been measured;
  the A36 run used the 344,671,744-byte dynamic variant.
