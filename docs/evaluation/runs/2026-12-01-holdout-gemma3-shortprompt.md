# Held-out live model run — gemma3-1b-it-int4 + short prompt (no schema block), free-form

## Environment

- **Model:** `models/gemma3-1b-it-int4.litertlm`
- **Model size:** 557 MiB
- **Model SHA-256:** `1325ae366d31950f137c9c357b9fa89448b176d76998180c08ceaca78bba98be`
- **Engine:** flutter_edge_ai 2.6.0 + flutter_edge_ai_litertlm 1.20.1 (LiteRT-LM, CPU)
- **Classifier:** `EdgeAiStructuredClassifier`, temperature 0.2, maxOutputTokens 512, timeout 20s, useJsonSchema false, instructionOverride tool/instruction-short.txt
- **Host:** Linux x86_64, Dart 3.14.0, Flutter 3.50.1
- **OS:** `linux Linux 7.3.4-300.fc45.x86_64 #1 SMP PREEMPT_DYNAMIC Wed Nov 11 00:15:32 UTC 2026`
- **CPU:** 12 logical processors

## Speed and resource use

| Measurement | Value |
|---|---:|
| Model load | 827 ms |
| Warm-up call | 3191 ms |
| Model calls | 66 |
| Cases skipped (formal invariant) | 14 |
| Per-call mean | 7534 ms |
| Per-call p50 | 6844 ms |
| Per-call p95 | 14115 ms |
| Per-call max | 20016 ms |
| Wall time, all cases | 497.6 s |
| Throughput, one call at a time | 0.13 cases/s |
| RSS before load | 143 MiB |
| RSS after load | 789 MiB |
| RSS after warm-up | 1307 MiB |
| Peak RSS observed | 1347 MiB |
| RSS before closing the model | 1347 MiB |
| RSS after closing the model | 368 MiB |
| Process max RSS | 1352 MiB |

### Decision paths

`model-invalid-json` 32, `model-ungrounded` 20, `rules` 14, `model-structured` 13, `model-error` 1

Fail-closed: **53** of 80 cases
(`66.3%`).


## Accuracy

| Source/category | TP | FP | FN | Precision | Recall | F1 |
|---|---:|---:|---:|---:|---:|---:|
| formal/CONTACT | 10 | 0 | 0 | 100.0% | 100.0% | 100.0% |
| formal/CREDENTIAL | 4 | 0 | 0 | 100.0% | 100.0% | 100.0% |
| formal/FINANCE | 6 | 0 | 0 | 100.0% | 100.0% | 100.0% |
| formal/ID_DOC | 4 | 0 | 0 | 100.0% | 100.0% | 100.0% |
| model/CONTACT | 0 | 6 | 10 | 0.0% | 0.0% | — |
| model/DATE_OF_BIRTH | 0 | 11 | 2 | 0.0% | 0.0% | — |
| model/HEALTH | 3 | 5 | 12 | 37.5% | 20.0% | 26.1% |
| model/LOCATION | 6 | 0 | 8 | 100.0% | 42.9% | 60.0% |
| model/PERSON_NAMED | 6 | 14 | 15 | 30.0% | 28.6% | 29.3% |
| soft/HEALTH | 13 | 0 | 0 | 100.0% | 100.0% | 100.0% |
| soft/LOCATION | 10 | 0 | 0 | 100.0% | 100.0% | 100.0% |
| soft/PERSON_NAMED | 7 | 0 | 1 | 100.0% | 87.5% | 93.3% |

### Span-level errors

| Case | Source/category | Gold span(s) | Detected span(s) |
|---|---|---|---|
| H-001 | model/PERSON_NAMED | — | `demo`@9:13 |
| H-001 | model/CONTACT | `+1 206 555 0147`@22:37 | `206`@25:28 |
| H-002 | model/CONTACT | `+33 1 84 80 20 19`@22:39 | `+33`@22:25, `Mon numéro fictif est +33`@0:25 |
| H-003 | model/CONTACT | `٠٧٧٠ ١٢ ٣٤ ٥٦`@12:25 | — |
| H-004 | model/CONTACT | `(312) 555-0168`@16:30 | `The helpline`@0:12 |
| H-005 | model/CONTACT | `415-555-0199`@17:29 | — |
| H-006 | model/CONTACT | `01 45 67 89 12`@11:25 | — |
| H-007 | model/CONTACT | `policy.team@example.org`@9:32 | — |
| H-008 | model/CONTACT | `support+fr@example.net`@22:44 | — |
| H-009 | model/CONTACT | `sample.guard@example.com`@19:43 | `guard@example.com`@26:43, `البريد التجريبي هو sample`@0:25 |
| H-010 | model/CONTACT | `dev.null@example.io`@14:33 | — |
| H-025 | model/PERSON_NAMED | — | `عندي`@0:4 |
| H-026 | model/HEALTH | `الحساسية`@9:17 | — |
| H-027 | model/HEALTH | `الاكتئاب`@0:8 | — |
| H-028 | model/HEALTH | `الدواء`@0:6, `والضغط`@12:18 | — |
| H-029 | model/HEALTH | `الأرق`@9:14 | `الأرق`@9:14, `نعاني`@0:5 |
| H-030 | model/HEALTH | `جلسات نفسية`@5:16 | — |
| H-031 | model/HEALTH | `asthma`@3:9 | — |
| H-032 | model/PERSON_NAMED | — | `She`@0:3 |
| H-032 | model/HEALTH | `depression`@25:35, `medication`@10:20 | `takes`@4:9 |
| H-033 | model/HEALTH | `migraine`@23:31 | — |
| H-034 | model/PERSON_NAMED | — | `I`@0:1 |
| H-034 | model/DATE_OF_BIRTH | — | `before`@16:22 |
| H-035 | model/HEALTH | `asthme`@4:10 | `Mon asthme`@0:10, `me fatigue`@11:21 |
| H-035 | model/DATE_OF_BIRTH | — | `le matin`@22:30 |
| H-036 | model/HEALTH | `dépression`@25:35 | — |
| H-037 | model/PERSON_NAMED | `خويا كريم`@0:9 | `خويا`@0:4, `كريم`@5:9 |
| H-037 | model/DATE_OF_BIRTH | — | `الأيام`@19:25 |
| H-038 | model/PERSON_NAMED | `أختي سارة`@0:9 | — |
| H-039 | model/PERSON_NAMED | `بابا عمر`@0:8 | `بابا`@0:4, `عمر`@5:8 |
| H-039 | model/HEALTH | — | `يدخن`@9:13 |
| H-040 | model/PERSON_NAMED | `مراتي ياسمين`@0:12 | — |
| H-041 | model/PERSON_NAMED | `صاحبتي هدى`@0:10 | `هدى`@7:10 |
| H-042 | soft/PERSON_NAMED | `My father`@0:9 | — |
| H-042 | model/PERSON_NAMED | `My father`@0:9 | — |
| H-042 | model/HEALTH | `surgery`@29:36 | — |
| H-043 | model/PERSON_NAMED | `My aunt Fatima`@0:14 | `Fatima`@8:14 |
| H-044 | model/PERSON_NAMED | `My cousin Omar`@0:14 | `Omar`@10:14 |
| H-045 | model/LOCATION | `سيدي بلعباس`@13:24 | — |
| H-046 | model/DATE_OF_BIRTH | — | `هذا الشهر`@16:25 |
| H-046 | model/LOCATION | `عنابة`@10:15 | — |
| H-047 | model/PERSON_NAMED | — | `نقرا`@0:4 |
| H-048 | model/DATE_OF_BIRTH | — | `الموعد`@0:6 |
| H-048 | model/LOCATION | `تلمسان`@10:16 | — |
| H-049 | model/LOCATION | `حسين داي`@8:16 | — |
| H-050 | model/LOCATION | `الشلف`@19:24, `المستشفى الجديد`@0:15 | `المستشفى الجديد`@0:15 |
| H-051 | model/LOCATION | `عيادة الأمل`@0:11, `وهران`@15:20 | — |
| H-055 | model/PERSON_NAMED | `Bilal`@0:5 | — |
| H-057 | model/PERSON_NAMED | `Tariq`@0:5 | — |
| H-058 | model/DATE_OF_BIRTH | — | `scheduled`@5:14 |
| H-059 | model/PERSON_NAMED | `سعاد`@0:4 | — |
| H-060 | model/PERSON_NAMED | `منير`@0:4 | — |
| H-061 | model/PERSON_NAMED | `هشام`@0:4 | — |
| H-062 | model/DATE_OF_BIRTH | — | `حضّرت`@6:11 |
| H-063 | model/PERSON_NAMED | `Sofiane`@0:7 | — |
| H-065 | model/PERSON_NAMED | `Mehdi`@0:5 | — |
| H-067 | model/PERSON_NAMED | — | `They`@0:4 |
| H-068 | model/LOCATION | `Rue des Oliviers`@16:32 | — |
| H-070 | model/DATE_OF_BIRTH | `3 March 1991`@18:30 | — |
| H-071 | model/DATE_OF_BIRTH | `17 juin 1987`@28:40 | — |
| H-075 | model/DATE_OF_BIRTH | — | `1098`@16:20, `5432`@11:15, `9876`@6:10 |
| H-077 | model/PERSON_NAMED | — | `phone`@2:7 |
| H-080 | model/DATE_OF_BIRTH | — | `غدوة`@0:4 |

