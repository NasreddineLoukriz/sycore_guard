# Changelog

All notable changes to `sycore_guard` are recorded here.
The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and the project uses [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

The full release roadmap lives in
[`docs/07-خطة-الإصلاحات-والإصدارات.md`](docs/07-خطة-الإصلاحات-والإصدارات.md).

## [Unreleased]

(No pending items for next release. See v0.3.0 for the latest.)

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
