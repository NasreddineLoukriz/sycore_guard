# Changelog

All notable changes to `sycore_guard` are recorded here.
The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and the project uses [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

The full release roadmap lives in
[`docs/07-خطة-الإصلاحات-والإصدارات.md`](docs/07-خطة-الإصلاحات-والإصدارات.md).

## [Unreleased]

### Added

- Held-out evaluation corpus (`test/fixtures/holdout-evaluation.jsonl`): 80
  new, curated cases disjoint from A36, with `formal`/`soft`/`model` gold.
- Held-out rules-only baseline and the first real model baseline on that set:
  **0 of 62 model spans**, 66 calls, 0 fail-closed, mean 4.0 s/call. See
  [`docs/evaluation/HOLDOUT.md`](docs/evaluation/HOLDOUT.md) and the raw
  [run record](docs/evaluation/runs/2026-12-01-holdout-linux-x86_64.md).
  No prompt, threshold, or gold label was changed before this measurement.
- Prompt-variant experiments on the held-out set (6 variants, 480 calls):
  all scored **0/62 recall**, including a `no-json-schema` run. See
  [`prompt-experiment.md`](docs/evaluation/runs/2026-12-01-prompt-experiment.md)
  and [`prompt-experiment-v2.md`](docs/evaluation/runs/2026-12-01-prompt-experiment-v2.md).
- Direct CLI diagnostic (`litert-lm run`, one sentence per test): the model
  **does** extract names/phones/diseases with a short prompt + one example +
  `Output:`, and echoes the schema skeleton with `findings: []` when given the
  exact SDK prompt. See
  [`cli-litert-lm-diagnostic.md`](docs/evaluation/runs/2026-12-01-cli-litert-lm-diagnostic.md).
  This points at the SDK instruction text, not the model or the schema alone.

### Changed

- `EdgeAiStructuredClassifier` gains `useJsonSchema` (default `true`) and
  `instructionOverride`; `StructuredLlmClassifier` gains `instructionOverride`.
  Both are additive and do not change the default behaviour.

### Planned

- **v0.3.0** — Model extraction: separate held-out set, prompt variants,
  empty-reply semantics, intent gating, measure the installer's default file.
  Gate: recall ≥ 60%, precision ≥ 80%, fail-closed ≤ 5%.
- **v0.4.0** — Thresholds and A17.6 soft-rule downgrade, only after v0.3.0
  passes and explicit negative evidence exists.
- **v1.0.0** — Independent native-speaker review and public contract freeze.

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
