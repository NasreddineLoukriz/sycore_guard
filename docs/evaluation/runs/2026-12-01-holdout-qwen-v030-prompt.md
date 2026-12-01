# Held-out live model run — Qwen3-0.6B + SDK v0.3.0 prompt

## Environment

- **Model:** `models/Qwen3-0.6B_dynamic_wi4b32_afp32.litertlm`
- **Model size:** 329 MiB
- **Model SHA-256:** `03e7da1eb1108b50dffaa9bb52cc7bcbad2eb0c66ca990267f480c1e545d2856`
- **Engine:** flutter_edge_ai 2.6.0 + flutter_edge_ai_litertlm 1.20.1 (LiteRT-LM, CPU)
- **Classifier:** `EdgeAiStructuredClassifier`, temperature 0.2, maxOutputTokens 512, timeout 20s
- **Host:** Linux x86_64, Dart 3.14.0, Flutter 3.50.1
- **OS:** `linux Linux 7.3.4-300.fc45.x86_64 #1 SMP PREEMPT_DYNAMIC Wed Nov 11 00:15:32 UTC 2026`
- **CPU:** 12 logical processors

## Speed and resource use

| Measurement | Value |
|---|---:|
| Model load | 1908 ms |
| Warm-up call | 14571 ms |
| Model calls | 66 |
| Cases skipped (formal invariant) | 14 |
| Per-call mean | 12813 ms |
| Per-call p50 | 12854 ms |
| Per-call p95 | 16096 ms |
| Per-call max | 20005 ms |
| Wall time, all cases | 846.1 s |
| Throughput, one call at a time | 0.08 cases/s |
| RSS before load | 143 MiB |
| RSS after load | 677 MiB |
| RSS after warm-up | 1140 MiB |
| Peak RSS observed | 1191 MiB |
| RSS before closing the model | 1189 MiB |
| RSS after closing the model | 670 MiB |
| Process max RSS | 1249 MiB |

### Decision paths

`model-ungrounded` 45, `model-structured` 20, `rules` 14, `model-error` 1

Fail-closed: **46** of 80 cases
(`57.5%`).


## Accuracy

| Source/category | TP | FP | FN | Precision | Recall | F1 |
|---|---:|---:|---:|---:|---:|---:|
| formal/CONTACT | 10 | 0 | 0 | 100.0% | 100.0% | 100.0% |
| formal/CREDENTIAL | 4 | 0 | 0 | 100.0% | 100.0% | 100.0% |
| formal/FINANCE | 6 | 0 | 0 | 100.0% | 100.0% | 100.0% |
| formal/ID_DOC | 4 | 0 | 0 | 100.0% | 100.0% | 100.0% |
| model/CONTACT | 3 | 10 | 7 | 23.1% | 30.0% | 26.1% |
| model/CREDENTIAL | 0 | 16 | 0 | 0.0% | — | — |
| model/DATE_OF_BIRTH | 1 | 18 | 1 | 5.3% | 50.0% | 9.5% |
| model/HEALTH | 0 | 0 | 15 | — | 0.0% | — |
| model/ID_DOC | 0 | 1 | 0 | 0.0% | — | — |
| model/LOCATION | 2 | 3 | 12 | 40.0% | 14.3% | 21.1% |
| model/PERSON_NAMED | 11 | 7 | 10 | 61.1% | 52.4% | 56.4% |
| soft/HEALTH | 13 | 0 | 0 | 100.0% | 100.0% | 100.0% |
| soft/LOCATION | 10 | 0 | 0 | 100.0% | 100.0% | 100.0% |
| soft/PERSON_NAMED | 7 | 0 | 1 | 100.0% | 87.5% | 93.3% |

### Span-level errors

| Case | Source/category | Gold span(s) | Detected span(s) |
|---|---|---|---|
| H-001 | model/DATE_OF_BIRTH | — | `Ring the demo desk`@0:18 |
| H-001 | model/CREDENTIAL | — | `on +1 206 555 0147`@19:37 |
| H-002 | model/CONTACT | `+33 1 84 80 20 19`@22:39 | — |
| H-003 | model/CONTACT | `٠٧٧٠ ١٢ ٣٤ ٥٦`@12:25 | `٠٧٧٠`@12:16 |
| H-003 | model/DATE_OF_BIRTH | — | `١٢ ٣٤ ٥٦`@17:25 |
| H-004 | model/CONTACT | `(312) 555-0168`@16:30 | — |
| H-005 | model/CONTACT | `415-555-0199`@17:29 | `415-555-0199`@17:29, `Reach the lab at 415-555-0199`@0:29 |
| H-006 | model/CONTACT | `01 45 67 89 12`@11:25 | — |
| H-007 | model/CONTACT | `policy.team@example.org`@9:32 | `Write to policy.team@example.org`@0:32 |
| H-007 | model/CREDENTIAL | — | `policy.team@example.org`@9:32 |
| H-007 | model/LOCATION | — | `for the test`@33:45 |
| H-008 | model/CONTACT | `support+fr@example.net`@22:44 | — |
| H-009 | model/PERSON_NAMED | — | `sample.guard`@19:31 |
| H-009 | model/ID_DOC | — | `sample.guard`@19:31 |
| H-009 | model/CONTACT | `sample.guard@example.com`@19:43 | `example.com`@32:43 |
| H-025 | model/PERSON_NAMED | — | `الربو`@5:10 |
| H-025 | model/LOCATION | — | `من الصغر`@11:19 |
| H-025 | model/HEALTH | `الربو`@5:10 | — |
| H-026 | model/CREDENTIAL | — | `الحساسية`@9:17 |
| H-026 | model/DATE_OF_BIRTH | — | `في الربيع`@18:27 |
| H-026 | model/HEALTH | `الحساسية`@9:17 | — |
| H-027 | model/HEALTH | `الاكتئاب`@0:8 | — |
| H-028 | model/DATE_OF_BIRTH | — | `الضغط عالي`@13:23 |
| H-028 | model/HEALTH | `الدواء`@0:6, `والضغط`@12:18 | — |
| H-029 | model/HEALTH | `الأرق`@9:14 | — |
| H-030 | model/PERSON_NAMED | — | `عندي`@0:4 |
| H-030 | model/CREDENTIAL | — | `نفسية`@11:16 |
| H-030 | model/DATE_OF_BIRTH | — | `كل أسبوع`@17:25 |
| H-030 | model/HEALTH | `جلسات نفسية`@5:16 | — |
| H-031 | model/HEALTH | `asthma`@3:9 | — |
| H-032 | model/PERSON_NAMED | — | `She`@0:3 |
| H-032 | model/CONTACT | — | `takes`@4:9 |
| H-032 | model/CREDENTIAL | — | `medication`@10:20 |
| H-032 | model/HEALTH | `depression`@25:35, `medication`@10:20 | — |
| H-033 | model/HEALTH | `migraine`@23:31 | — |
| H-034 | model/DATE_OF_BIRTH | — | `I have insomnia`@0:15 |
| H-034 | model/HEALTH | `insomnia`@7:15 | — |
| H-035 | model/HEALTH | `asthme`@4:10 | — |
| H-036 | model/HEALTH | `dépression`@25:35 | — |
| H-037 | model/PERSON_NAMED | `خويا كريم`@0:9 | `خويا`@0:4 |
| H-038 | model/DATE_OF_BIRTH | — | `العمل`@20:25 |
| H-038 | model/PERSON_NAMED | `أختي سارة`@0:9 | — |
| H-039 | model/PERSON_NAMED | `بابا عمر`@0:8 | — |
| H-040 | model/PERSON_NAMED | `مراتي ياسمين`@0:12 | `مراتي`@0:5 |
| H-040 | model/CONTACT | — | `ياسمين`@6:12 |
| H-040 | model/CREDENTIAL | — | `القراءة`@17:24 |
| H-041 | model/PERSON_NAMED | `صاحبتي هدى`@0:10 | — |
| H-042 | soft/PERSON_NAMED | `My father`@0:9 | — |
| H-042 | model/DATE_OF_BIRTH | — | `from`@24:28, `recovering`@13:23 |
| H-042 | model/HEALTH | `surgery`@29:36 | — |
| H-043 | model/LOCATION | — | `visits`@15:21 |
| H-043 | model/DATE_OF_BIRTH | — | `every`@22:27 |
| H-044 | model/CREDENTIAL | — | `studies`@15:22 |
| H-044 | model/DATE_OF_BIRTH | — | `engineering`@23:34 |
| H-045 | model/LOCATION | `سيدي بلعباس`@13:24 | — |
| H-046 | model/LOCATION | `عنابة`@10:15 | — |
| H-048 | model/LOCATION | `تلمسان`@10:16 | — |
| H-049 | model/PERSON_NAMED | — | `حسين`@8:12 |
| H-049 | model/LOCATION | `حسين داي`@8:16 | — |
| H-050 | model/LOCATION | `الشلف`@19:24, `المستشفى الجديد`@0:15 | — |
| H-051 | model/LOCATION | `عيادة الأمل`@0:11, `وهران`@15:20 | `وهران`@15:20 |
| H-052 | model/LOCATION | `مسجد النور`@0:10 | — |
| H-053 | model/CREDENTIAL | — | `prepared`@6:14 |
| H-053 | model/DATE_OF_BIRTH | — | `budget`@19:25 |
| H-054 | model/CONTACT | — | `will`@6:10 |
| H-054 | model/DATE_OF_BIRTH | — | `present`@11:18 |
| H-055 | model/CREDENTIAL | — | `fixed`@6:11 |
| H-055 | model/DATE_OF_BIRTH | — | `deployment`@16:26 |
| H-055 | model/PERSON_NAMED | `Bilal`@0:5 | — |
| H-056 | model/CREDENTIAL | — | `translated`@6:16 |
| H-056 | model/DATE_OF_BIRTH | — | `summary`@21:28 |
| H-057 | model/CREDENTIAL | — | `approved`@6:14 |
| H-057 | model/DATE_OF_BIRTH | — | `the`@15:18 |
| H-058 | model/DATE_OF_BIRTH | — | `scheduled`@5:14 |
| H-058 | model/CREDENTIAL | — | `interview`@19:28 |
| H-059 | model/PERSON_NAMED | `سعاد`@0:4 | — |
| H-061 | model/PERSON_NAMED | `هشام`@0:4 | — |
| H-062 | model/PERSON_NAMED | `نبيلة`@0:5 | — |
| H-063 | model/CONTACT | — | `a`@22:23, `a`@4:5, `a`@8:9 |
| H-063 | model/CREDENTIAL | — | `corrigé`@10:17 |
| H-065 | model/PERSON_NAMED | `Mehdi`@0:5 | — |
| H-066 | model/LOCATION | `Maple Street`@18:30 | — |
| H-067 | model/LOCATION | `Oak Avenue`@17:27 | — |
| H-068 | model/LOCATION | `Rue des Oliviers`@16:32 | — |
| H-069 | model/LOCATION | `Avenue de la Gare`@16:33 | — |
| H-070 | model/DATE_OF_BIRTH | `3 March 1991`@18:30 | — |
| H-075 | model/DATE_OF_BIRTH | — | `Order 9876 5432 1098 7654`@0:25 |
| H-075 | model/CREDENTIAL | — | `arrived`@26:33 |
| H-076 | model/CREDENTIAL | — | `5555 5555 5555 4445`@16:35, `invalid`@39:46 |

