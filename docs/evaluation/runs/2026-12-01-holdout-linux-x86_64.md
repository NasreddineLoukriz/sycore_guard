# سجل تشغيل مجموعة التحقق الخارجية — 2026-12-01 (Linux x86_64)

هذا سجل خام من مختبر `labs/model-probe`، وليس نتيجة مُجمّلة من واجهة التطبيق.
شُغّل عبر `EdgeAiStructuredClassifier` نفسه في `sycore_guard`، على نفس ملف
`.litertlm` الديناميكي المستخدم في تشغيل A36 (329 MiB)، وليس الملف الافتراضي
في `GuardModelInstaller` (613,722,264 بايت) الذي لم يُقس بعد.

- **المجموعة:** `test/fixtures/holdout-evaluation.jsonl` — 80 حالة جديدة،
  غير مأخوذة من A36 (يُتحقق من ذلك في `test/evaluation/holdout_corpus_test.dart`).
- **الأمر:**
  `A36_CORPUS=.../holdout-evaluation.jsonl A36_TITLE='Held-out live model run (baseline)' A36_OUT=results/holdout-live.jsonl A36_REPORT=results/holdout-live.md ./tool/run_a36.sh`
- **الحالات:** 80 (66 استدعاء نموذج؛ 14 حُسمت بقاعدة formal invariant قبل النموذج).
- **الاكتمال:** 80/80، ولا حالة واحدة fail-closed.
- **النتيجة المختصرة:** النموذج لم يُنتج أي finding: **0 TP، 0 FP، 62 FN**.
  precision غير معرّفة (لا تنبؤات)، recall = 0% لكل فئات model الخمس.
- **القواعد وحدها:** formal 100% precision/recall في الفئات الأربع؛ soft 100%
  في HEALTH/LOCATION، و87.5% recall في PERSON_NAMED (حالة `My father` وحدها).
- **السجل الخام لكل حالة:** [`2026-12-01-holdout-live.jsonl`](2026-12-01-holdout-live.jsonl)
  (80 سجلاً: الزمن، `decidedBy`، والـspans).
- **السبب المباشر:** كل رد كان JSON صحيحاً بلا findings؛ لا تغيير في prompt
  ولا في العتبات ولا في gold قبل هذا القياس.

## التقرير الخام

# Held-out live model run (baseline)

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
| Model load | 1762 ms |
| Warm-up call | 2987 ms |
| Model calls | 66 |
| Cases skipped (formal invariant) | 14 |
| Per-call mean | 4014 ms |
| Per-call p50 | 3802 ms |
| Per-call p95 | 5243 ms |
| Per-call max | 5841 ms |
| Wall time, all cases | 265.2 s |
| Throughput, one call at a time | 0.25 cases/s |
| RSS before load | 144 MiB |
| RSS after load | 724 MiB |
| RSS after warm-up | 1087 MiB |
| Peak RSS observed | 1169 MiB |
| RSS before closing the model | 1169 MiB |
| RSS after closing the model | 651 MiB |
| Process max RSS | 1169 MiB |

### Decision paths

`model-structured` 66, `rules` 14

Fail-closed: **0** of 80 cases
(`0.0%`).


## Accuracy

| Source/category | TP | FP | FN | Precision | Recall | F1 |
|---|---:|---:|---:|---:|---:|---:|
| formal/CONTACT | 10 | 0 | 0 | 100.0% | 100.0% | 100.0% |
| formal/CREDENTIAL | 4 | 0 | 0 | 100.0% | 100.0% | 100.0% |
| formal/FINANCE | 6 | 0 | 0 | 100.0% | 100.0% | 100.0% |
| formal/ID_DOC | 4 | 0 | 0 | 100.0% | 100.0% | 100.0% |
| model/CONTACT | 0 | 0 | 10 | — | 0.0% | — |
| model/DATE_OF_BIRTH | 0 | 0 | 2 | — | 0.0% | — |
| model/HEALTH | 0 | 0 | 15 | — | 0.0% | — |
| model/LOCATION | 0 | 0 | 14 | — | 0.0% | — |
| model/PERSON_NAMED | 0 | 0 | 21 | — | 0.0% | — |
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
| H-006 | model/CONTACT | `01 45 67 89 12`@11:25 | — |
| H-007 | model/CONTACT | `policy.team@example.org`@9:32 | — |
| H-008 | model/CONTACT | `support+fr@example.net`@22:44 | — |
| H-009 | model/CONTACT | `sample.guard@example.com`@19:43 | — |
| H-010 | model/CONTACT | `dev.null@example.io`@14:33 | — |
| H-025 | model/HEALTH | `الربو`@5:10 | — |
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
| H-052 | model/LOCATION | `مسجد النور`@0:10 | — |
| H-053 | model/PERSON_NAMED | `Hakim`@0:5 | — |
| H-054 | model/PERSON_NAMED | `Salma`@0:5 | — |
| H-055 | model/PERSON_NAMED | `Bilal`@0:5 | — |
| H-056 | model/PERSON_NAMED | `Imane`@0:5 | — |
| H-057 | model/PERSON_NAMED | `Tariq`@0:5 | — |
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

