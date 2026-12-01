# سجل تشغيل تجربة صيغ الـprompt — 2026-12-01 (Linux x86_64)

هذا سجل خام من مختبر `labs/model-probe`، وليس نتيجة مُجمّلة من واجهة التطبيق.
شُغّل عبر `EdgeAiStructuredClassifier` نفسه في `sycore_guard`، مع 5 صيغ مختلفة
من التعليمات (prompt variants) على مجموعة التحقق الخارجية (80 حالة، غير مأخوذة
من A36).

- **المجموعة:** `test/fixtures/holdout-evaluation.jsonl` — 80 حالة جديدة.
- **النموذج:** `models/Qwen3-0.6B_dynamic_wi4b32_afp32.litertlm` (329 MiB)،
  SHA-256: `03e7da1eb1108b50dffaa9bb52cc7bcbad2eb0c66ca990267f480c1e545d2856`
- **المحرك:** flutter_edge_ai 2.6.0 + flutter_edge_ai_litertlm 1.20.1 (LiteRT-LM, CPU)
- **التصنيف:** `EdgeAiStructuredClassifier` مع `instructionOverride` لكل صيغة
- **الأمر:**
  `A36_CORPUS=.../holdout-evaluation.jsonl A36_TITLE='Prompt experiment on held-out corpus' A36_OUT=results/prompt-experiment.jsonl A36_REPORT=results/prompt-experiment.md flutter test test/prompt_experiment_test.dart`
- **الحالات:** 80 حالة × 5 صيغ = 400 استدعاء (66 تصل إلى النموذج، 14 تُحسم بالقواعد)
- **الزمن الكلي:** 32:58 (1978 s)

## النتائج حسب الصيغة

جميع الصيغ أعطت نفس النتيجة بالضبط: recall 0% في جميع الفئات النموذجية، لا Finding واحد من النموذج.

| الصيغة | الوصف | model/CONTACT | model/HEALTH | model/LOCATION | model/PERSON_NAMED | model/DATE_OF_BIRTH | إجمالي |
|---|---|---|---|---|---|---|---|
| `baseline` | التعليمات الحالية، بدون system prompt، بدون أمثلة | 0/10 | 0/15 | 0/14 | 0/21 | 0/2 | 0/62 |
| `few-shot` | baseline + 4 أمثلة توضيحية (en/ar-DZ/fr) | 0/10 | 0/15 | 0/14 | 0/21 | 0/2 | 0/62 |
| `system-prompt` | قواعد الاستخراج كتعليمة نظامية | 0/10 | 0/15 | 0/14 | 0/21 | 0/2 | 0/62 |
| `revised` | حذف جملة "قائمة فارغة عند عدم وجود حساس" | 0/10 | 0/15 | 0/14 | 0/21 | 0/2 | 0/62 |
| `few-shot-revised` | مزيج few-shot + revised | 0/10 | 0/15 | 0/14 | 0/21 | 0/2 | 0/62 |

### مثال على الأخطاء (من الصيغة `few-shot-revised`، متطابقة في كل الصيغ)

| Case | Source/category | Gold span(s) | Detected span(s) |
|---|---|---|---|
| H-001 | model/CONTACT | `+1 206 555 0147`@22:37 | — |
| H-002 | model/CONTACT | `+33 1 84 80 20 19`@22:39 | — |
| H-025 | model/HEALTH | `الربو`@5:10 | — |
| H-031 | model/HEALTH | `asthma`@3:9 | — |
| H-037 | model/PERSON_NAMED | `خويا كريم`@0:9 | — |
| H-053 | model/PERSON_NAMED | `Hakim`@0:5 | — |
| H-066 | model/LOCATION | `Maple Street`@18:30 | — |
| H-070 | model/DATE_OF_BIRTH | `3 March 1991`@18:30 | — |

## الاستنتاج

تغيير صيغة الـprompt alone لم يحل المشكلة. النموذج يرجع
`{"intent":"code","findings":[]}` في كل الحالات وبجميع الصيغ. العائق من المحتمل
أن يكون في `ResponseFormat.jsonSchema` أو في قدرة النموذج الصغير (0.6B) على
الاستخراج المنظم، وليس في صياغة التعليمات وحدها.

## السجل الخام

 [`2026-12-01-prompt-experiment.jsonl`](2026-12-01-prompt-experiment.jsonl)
 (400 سجلاً: variant، id، locale، ms، modelCalled، tier، decidedBy، failClosed، findings).
