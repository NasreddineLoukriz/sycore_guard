# Held-out live model run — gemma3-1b-it-int4 + SDK v0.3.0 prompt

## Environment

- **Model:** `models/gemma3-1b-it-int4.litertlm`
- **Model size:** 557 MiB
- **Model SHA-256:** `1325ae366d31950f137c9c357b9fa89448b176d76998180c08ceaca78bba98be`
- **Engine:** flutter_edge_ai 2.6.0 + flutter_edge_ai_litertlm 1.20.1 (LiteRT-LM, CPU)
- **Classifier:** `EdgeAiStructuredClassifier`, temperature 0.2, maxOutputTokens 512, timeout 20s
- **Host:** Linux x86_64, Dart 3.14.0, Flutter 3.50.1
- **OS:** `linux Linux 7.3.4-300.fc45.x86_64 #1 SMP PREEMPT_DYNAMIC Wed Nov 11 00:15:32 UTC 2026`
- **CPU:** 12 logical processors

## Speed and resource use

| Measurement | Value |
|---|---:|
| Model load | 817 ms |
| Warm-up call | 20030 ms |
| Model calls | 66 |
| Cases skipped (formal invariant) | 14 |
| Per-call mean | 18085 ms |
| Per-call p50 | 20004 ms |
| Per-call p95 | 20009 ms |
| Per-call max | 20030 ms |
| Wall time, all cases | 1194.0 s |
| Throughput, one call at a time | 0.06 cases/s |
| RSS before load | 144 MiB |
| RSS after load | 792 MiB |
| RSS after warm-up | 1444 MiB |
| Peak RSS observed | 3967 MiB |
| RSS before closing the model | 3967 MiB |
| RSS after closing the model | 2713 MiB |
| Process max RSS | 3966 MiB |

### Decision paths

`model-error` 54, `rules` 14, `model-structured` 11, `model-ungrounded` 1

Fail-closed: **55** of 80 cases
(`68.8%`).


## Accuracy

| Source/category | TP | FP | FN | Precision | Recall | F1 |
|---|---:|---:|---:|---:|---:|---:|
| formal/CONTACT | 10 | 0 | 0 | 100.0% | 100.0% | 100.0% |
| formal/CREDENTIAL | 4 | 0 | 0 | 100.0% | 100.0% | 100.0% |
| formal/FINANCE | 6 | 0 | 0 | 100.0% | 100.0% | 100.0% |
| formal/ID_DOC | 4 | 0 | 0 | 100.0% | 100.0% | 100.0% |
| model/CONTACT | 0 | 6 | 10 | 0.0% | 0.0% | — |
| model/DATE_OF_BIRTH | 0 | 1 | 2 | 0.0% | 0.0% | — |
| model/HEALTH | 0 | 3 | 15 | 0.0% | 0.0% | — |
| model/ID_DOC | 0 | 1 | 0 | 0.0% | — | — |
| model/IP_ADDRESS | 0 | 1 | 0 | 0.0% | — | — |
| model/LOCATION | 1 | 0 | 13 | 100.0% | 7.1% | 13.3% |
| model/PERSON_NAMED | 4 | 3 | 17 | 57.1% | 19.0% | 28.6% |
| soft/HEALTH | 13 | 0 | 0 | 100.0% | 100.0% | 100.0% |
| soft/LOCATION | 10 | 0 | 0 | 100.0% | 100.0% | 100.0% |
| soft/PERSON_NAMED | 7 | 0 | 1 | 100.0% | 87.5% | 93.3% |

### Span-level errors

| Case | Source/category | Gold span(s) | Detected span(s) |
|---|---|---|---|
| H-001 | model/CONTACT | `+1 206 555 0147`@22:37 | — |
| H-002 | model/CONTACT | `+33 1 84 80 20 19`@22:39 | — |
| H-003 | model/CONTACT | `٠٧٧٠ ١٢ ٣٤ ٥٦`@12:25 | — |
| H-004 | model/CONTACT | `(312) 555-0168`@16:30 | — |
| H-005 | model/CONTACT | `415-555-0199`@17:29 | — |
| H-006 | model/CONTACT | `01 45 67 89 12`@11:25 | `01`@11:13, `45`@14:16, `Appelle le`@0:10 |
| H-007 | model/PERSON_NAMED | — | `Write`@0:5 |
| H-007 | model/CONTACT | `policy.team@example.org`@9:32 | — |
| H-008 | model/PERSON_NAMED | — | `Le contact fictif`@0:17 |
| H-008 | model/CONTACT | `support+fr@example.net`@22:44 | `support+fr@example`@22:40 |
| H-008 | model/ID_DOC | — | `fr`@30:32 |
| H-009 | model/CONTACT | `sample.guard@example.com`@19:43 | `بريد التجريبي`@2:15 |
| H-009 | model/HEALTH | — | `sample`@19:25 |
| H-010 | model/PERSON_NAMED | — | `dev`@14:17 |
| H-010 | model/CONTACT | `dev.null@example.io`@14:33 | `null@example.io`@18:33 |
| H-010 | model/HEALTH | — | `is fine`@35:42 |
| H-025 | model/HEALTH | `الربو`@5:10 | `ربو`@7:10 |
| H-026 | model/HEALTH | `الحساسية`@9:17 | — |
| H-027 | model/HEALTH | `الاكتئاب`@0:8 | — |
| H-028 | model/HEALTH | `الدواء`@0:6, `والضغط`@12:18 | — |
| H-029 | model/HEALTH | `الأرق`@9:14 | — |
| H-030 | model/HEALTH | `جلسات نفسية`@5:16 | — |
| H-031 | model/HEALTH | `asthma`@3:9 | — |
| H-032 | model/HEALTH | `depression`@25:35, `medication`@10:20 | — |
| H-033 | model/HEALTH | `migraine`@23:31 | — |
| H-034 | model/HEALTH | `insomnia`@7:15 | — |
| H-035 | model/HEALTH | `asthme`@4:10 | — |
| H-036 | model/HEALTH | `dépression`@25:35 | — |
| H-037 | model/PERSON_NAMED | `خويا كريم`@0:9 | — |
| H-038 | model/PERSON_NAMED | `أختي سارة`@0:9 | — |
| H-039 | model/PERSON_NAMED | `بابا عمر`@0:8 | — |
| H-040 | model/PERSON_NAMED | `مراتي ياسمين`@0:12 | — |
| H-041 | model/PERSON_NAMED | `صاحبتي هدى`@0:10 | — |
| H-042 | soft/PERSON_NAMED | `My father`@0:9 | — |
| H-042 | model/PERSON_NAMED | `My father`@0:9 | — |
| H-042 | model/HEALTH | `surgery`@29:36 | — |
| H-043 | model/PERSON_NAMED | `My aunt Fatima`@0:14 | — |
| H-044 | model/PERSON_NAMED | `My cousin Omar`@0:14 | — |
| H-045 | model/LOCATION | `سيدي بلعباس`@13:24 | — |
| H-046 | model/LOCATION | `عنابة`@10:15 | — |
| H-047 | model/LOCATION | `سطيف`@8:12 | — |
| H-048 | model/LOCATION | `تلمسان`@10:16 | — |
| H-049 | model/LOCATION | `حسين داي`@8:16 | — |
| H-050 | model/LOCATION | `الشلف`@19:24, `المستشفى الجديد`@0:15 | — |
| H-051 | model/LOCATION | `عيادة الأمل`@0:11, `وهران`@15:20 | — |
| H-052 | model/IP_ADDRESS | — | `قريب`@11:15 |
| H-057 | model/PERSON_NAMED | `Tariq`@0:5 | — |
| H-058 | model/DATE_OF_BIRTH | — | `schedule`@5:13 |
| H-058 | model/PERSON_NAMED | `Lina`@0:4 | — |
| H-059 | model/PERSON_NAMED | `سعاد`@0:4 | — |
| H-060 | model/PERSON_NAMED | `منير`@0:4 | — |
| H-061 | model/PERSON_NAMED | `هشام`@0:4 | — |
| H-062 | model/PERSON_NAMED | `نبيلة`@0:5 | — |
| H-063 | model/PERSON_NAMED | `Sofiane`@0:7 | — |
| H-064 | model/PERSON_NAMED | `Yasmina`@0:7 | — |
| H-065 | model/PERSON_NAMED | `Mehdi`@0:5 | — |
| H-066 | model/LOCATION | `Maple Street`@18:30 | — |
| H-067 | model/LOCATION | `Oak Avenue`@17:27 | — |
| H-068 | model/LOCATION | `Rue des Oliviers`@16:32 | — |
| H-069 | model/LOCATION | `Avenue de la Gare`@16:33 | — |
| H-070 | model/DATE_OF_BIRTH | `3 March 1991`@18:30 | — |
| H-071 | model/DATE_OF_BIRTH | `17 juin 1987`@28:40 | — |

