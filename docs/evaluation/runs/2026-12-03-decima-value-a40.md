# Decima value over rules — A40 (provisional corpus)

- **Date:** 2026-12-03
- **Harness:** `tool/decima_value/app` (Linux desktop, release)
- **Corpus:** [`decima_value_corpus.jsonl`](../decima_value_corpus.jsonl) — 201 cases
- **Generator:** `tool/decima_value/generate_corpus.py` (seed 20261203)
- **Per-case output:** [`runs/2026-12-03-decima-value-a40.jsonl`](2026-12-03-decima-value-a40.jsonl)
- **Status:** ⚠️ **provisional** — gold spans are known by construction (the
  value is inserted once by a template), but no human has reviewed the corpus.

## Method

Each case is a sentence built from a template with exactly one (or, for mixed
cases, two) PII values inserted. The label is the insertion span itself, so the
corpus cannot inherit the model's biases: the model never produced the gold.

Two guards run over the same text:

1. **Rules-only** — `SycoreGuard()` (formal checks + soft packs, no model).
2. **Rules + model** — `SycoreGuard(classifier: DecimaClassifier(model))`.

A gold span counts as detected when a finding with the matching stable code
(`codeForSchemaCategory`) overlaps it. A finding that overlaps no gold span is a
false positive. Exact matches are counted separately.

## Results

| Side | Gold spans | Detected | Exact | False positives | Recall | Exact rate |
|---|---:|---:|---:|---:|---:|---:|
| Rules-only | 196 | 66 | 41 | 0 | **33.7%** | 20.9% |
| Rules + Decima | 196 | 191 | 190 | 0 | **97.4%** | 96.9% |

| Category | Gold | Rules | Rules recall | Model | Model recall |
|---|---:|---:|---:|---:|---:|
| PERSON_NAME | 71 | 0 | 0% | 68 | 95.8% |
| DATE_OF_BIRTH | 38 | 0 | 0% | 38 | 100% |
| ADDRESS | 38 | 25 | 65.8% | 36 | 94.7% |
| PHONE | 18 | 18 | 100% | 18 | 100% |
| EMAIL | 11 | 11 | 100% | 11 | 100% |
| CARD | 4 | 4 | 100% | 4 | 100% |
| IBAN | 4 | 4 | 100% | 4 | 100% |
| NATIONAL_ID | 4 | 0 | 0% | 4 | 100% |
| PASSPORT | 4 | 4 | 100% | 4 | 100% |
| IP_ADDRESS | 4 | 0 | 0% | 4 | 100% |

- Cases where the rules missed every gold span: **115 / 201**.
- Cases where the combined guard still misses: **5 / 201**.
- New false positives from the model: **0**.
- Cases where the decision stayed `allow` despite a gold span:
  rules **113**, combined **5**.

## The five misses

| Case | Kind | Text | Gold |
|---|---|---|---|
| V-019 | address | البيت في 8 طريق الجامعة، عنابة. | `8 طريق الجامعة، عنابة` |
| V-059 | address | أقطن في 8 طريق الجامعة، عنابة. | `8 طريق الجامعة، عنابة` |
| V-082 | name | Thomas called this morning. | `Thomas` |
| V-099 | name | اتصل بي سامي صباحاً. | `سامي` |
| V-115 | name | اتصل بي كريم صباحاً. | `كريم` |

Three are names at a sentence boundary or after a short Arabic verb phrase; two
are the same address. They are recorded, not tuned: adjusting the decoder to
pass five template cases would be fitting the corpus.

## Conclusion

On this provisional set the model adds **+110 detected spans** over the rules
(**+56.1 points of recall**) with **no new false positives**, and the value is
concentrated exactly where the deterministic layer has no detector: names,
dates of birth, addresses and national IDs. This closes the *measurement* part
of A40; the corpus still needs a human review before its numbers are treated as
final.
