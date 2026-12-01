# سجل تشغيل تجربة صيغ الـprompt (v2) — 2026-12-01 (Linux x86_64)

هذا سجل خام من مختبر `labs/model-probe`، وليس نتيجة مُجمّلة من واجهة التطبيق.
شُغّل عبر `EdgeAiStructuredClassifier` نفسه في `sycore_guard`، مع 6 صيغ مختلفة
من التعليمات (prompt variants) على مجموعة التحقق الخارجية (80 حالة، غير مأخوذة
من A36).

- **المجموعة:** `test/fixtures/holdout-evaluation.jsonl` — 80 حالة جديدة.
- **النموذج:** `models/Qwen3-0.6B_dynamic_wi4b32_afp32.litertlm` (329 MiB)،
  SHA-256: `03e7da1eb1108b50dffaa9bb52cc7bcbad2eb0c66ca990267f480c1e545d2856`
- **المحرك:** flutter_edge_ai 2.6.0 + flutter_edge_ai_litertlm 1.20.1 (LiteRT-LM, CPU)
- **التصنيف:** `EdgeAiStructuredClassifier` مع `useJsonSchema` و `instructionOverride`
- **الأمر:**
  `A36_CORPUS=.../holdout-evaluation.jsonl A36_TITLE='Prompt experiment with no-json-schema variant' A36_OUT=results/prompt-experiment-v2.jsonl A36_REPORT=results/prompt-experiment-v2.md flutter test test/prompt_experiment_test.dart`
- **الحالات:** 80 حالة × 6 صيوع = 480 استدعاء (66 تصل إلى النموذج، 14 تُحسم بالقواعد)
- **الزمن الكلي:** 45:56 (2756 s)

## النتائج حسب الصيغة

جميع الصيوع أعطت نفس النتيجة بالضبط: recall 0% في جميع الفئات النموذجية، لا Finding واحد من النموذج.

| الصيغة | الوصف | model/CONTACT | model/HEALTH | model/LOCATION | model/PERSON_NAMED | model/DATE_OF_BIRTH | إجمالي |
|---|---|---|---|---|---|---|---|
| `baseline` | التعليمات الحالية، بدون system prompt، بدون أمثلة | 0/10 | 0/15 | 0/14 | 0/21 | 0/2 | 0/62 |
| `few-shot` | baseline + 4 أمثلة توضيحية (en/ar-DZ/fr) | 0/10 | 0/15 | 0/14 | 0/21 | 0/2 | 0/62 |
| `system-prompt` | قواعد الاستخراج كتعليمة نظامية | 0/10 | 0/15 | 0/14 | 0/21 | 0/2 | 0/62 |
| `revised` | حذف جملة "قائمة فارغة عند عدم وجود حساس" | 0/10 | 0/15 | 0/14 | 0/21 | 0/2 | 0/62 |
| `few-shot-revised` | مزيج few-shot + revised | 0/10 | 0/15 | 0/14 | 0/21 | 0/2 | 0/62 |
| `no-json-schema` | تعليمات حرة بدون `ResponseFormat.jsonSchema` | 0/10 | 0/15 | 0/14 | 0/21 | 0/2 | 0/62 |

### مثال على الأخطاء (من الصيغة `no-json-schema`، متطابقة في كل الصيوع)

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

## الاستنتاج النهائي

**المشكلة ليست في `ResponseFormat.jsonSchema`.** حتى مع تعليمات حرة بدون مخطط JSON، النموذج يرجع `findings: []` في كل الحالات. العائق من المحتمل أن يكون في:

1. **قدرة النموذج الصغير (0.6B) على الاستخراج المنظم** — ربما يكون النموذج صغير جداً لمهمة الاستخراج، خاصة مع العربية والفرنسية.
2. **بيانات التدريب** — قد يكون النموذج لم يُدرب على استخراج البيانات الشخصية باللغات الثلاث.
3. **التعليمات نفسها** — ربما تحتاج تعليمات أكثر تحديداً أو مختلفة تماماً.

**النتيجة:** النموذج actuel غير صالح ككاشف سياقي على مجموعة لم يرها. البوابة المعلنة مسبقاً في `docs/07` لم تُجتز بعد (recall 0% < 60%).

## السجل الخام

 [`2026-12-01-prompt-experiment-v2.jsonl`](2026-12-01-prompt-experiment-v2.jsonl)
 (480 سطراً: variant، id، locale، ms، modelCalled، tier، decidedBy، failClosed، findings).

## الخطوة التالية

قبل التفكير في نموذج أكبر أو تغييرات أخرى، يجب:

1. **قياس الملف الافتراضي للمثبّت** (613,722,264 بايت) — لم يُقس بعد.
2. **مراجعة البيانات التي تدرب عليها النموذج** — هل يوجد أي تدريب للاستخراج بالعربية/الفرنسية؟
3. **التثبيت النهائي للقواعد-first** — النموذج يبقى تجريبياً ومغلقاً افتراضياً حتى إشعار آخر.