# مقارنة النماذج مع تعليمات v0.3.0 على مجموعة التحقق (2026-12-01)

هذا السجل يوثّق تشغيل النموذج `gemma3-1b-it-int4` (المطلوب) مقابل خط الأساس
`Qwen3-0.6B`، ثم يعزل أثر **تغيير النموذج** عن أثر **تغيير التعليمات** عن أثر
**`ResponseFormat.jsonSchema`**.

كل التشغيلات استخدمت:

- نفس المجموعة: `test/fixtures/holdout-evaluation.jsonl` (80 حالة، 62 وسم
  `model`، 9 سلبيات).
- نفس الـharness: `labs/model-probe/test/a36_live_test.dart` مع
  `EdgeAiStructuredClassifier` الحقيقي.
- نفس المهلة (20 s) و`maxOutputTokens=512` و`temperature=0.2`.
- تقييم span-exact نفسه (`A36Evaluator`)، بلا أي تعديل على gold.

## البيئة

| البند | القيمة |
|---|---|
| النماذج | `gemma3-1b-it-int4.litertlm` (557 MiB، SHA-256 `1325ae36…98be`) و`Qwen3-0.6B_dynamic_wi4b32_afp32.litertlm` (329 MiB، SHA-256 `03e7da1e…2856`) |
| المحرّك | flutter_edge_ai 2.6.0 + flutter_edge_ai_litertlm 1.20.1 (LiteRT-LM، CPU) |
| العتاد | Intel i5-1235U، 12 logical processors، Linux x86_64 |
| Dart / Flutter | 3.14.0 / 3.50.1 |

## الجدول الرئيسي

| # | النموذج | التعليمات | `jsonSchema` | استدعاءات | متوسط/استدعاء | الزمن الكلي | fail-closed | TP/FP/FN | Precision | Recall |
|---|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| **A** | Qwen3-0.6B | القديمة (قبل v0.3.0) | نعم | 66 | 4014 ms | 264.9 s | 0/80 (0.0%) | 0/0/62 | — | 0.0% |
| **B** | Qwen3-0.6B | v0.3.0 | نعم | 66 | 12813 ms | 845.6 s | 46/80 (57.5%) | 17/55/45 | 23.6% | 27.4% |
| **C** | gemma3-1b-it | v0.3.0 | نعم | 66 | 18085 ms | 1193.6 s | 55/80 (68.8%) | 5/15/57 | 25.0% | 8.1% |
| **D** | gemma3-1b-it | v0.3.0 | لا | 66 | 16564 ms | 1093.2 s | 66/80 (82.5%) | 0/0/62 | — | 0.0% |
| **E** | gemma3-1b-it | قصيرة† | لا | 66 | 7534 ms | 497.2 s | 53/80 (66.2%) | 15/36/47 | 29.4% | 24.2% |

† التعليمات القصيرة هي نفس قائمة الفئات الثلاث عشرة ومثال v0.3.0، **بلا كتلة
`jsonEncode(structuredExtractionSchema)`**. الملف:
[`2026-12-01-instruction-short.txt`](2026-12-01-instruction-short.txt).

الأرقام أعلاه محسوبة من ملفات JSONL الخام (span-exact، مع استبعاد `SELF_HARM`
وT4 كما في المُقيّم)، وليست مأخوذة من ملخص الـharness.

## ماذا يعزل كل صف؟

- **A → B**: أثر تعليمات v0.3.0 وحدها، على نفس النموذج (Qwen3-0.6B) ونفس
  المجموعة. النتيجة: PERSON_NAMED من 0% إلى 52.4%، لكن precision الكلي 23.6%،
  وfail-closed من 0% إلى 57.5%، والزمن ×3.2.
- **B → C**: أثر استبدال النموذج بـgemma3 تحت نفس التعليمات. النتيجة: recall
  ينخفض (27.4% → 8.1%) والزمن يرتفع (12.8 s → 18.1 s)، لأن prefill مع
  `jsonSchema` بلغ 13–16 s.
- **C → D**: أثر إزالة `jsonSchema` فقط، مع بقاء كتلة المخطط داخل النص.
  النتيجة: صفر spans و29 ردًا `invalid-json` و37 مهلة؛ أي أن إزالة القيد
  الصارم لا تكفي ما دام المخطط مكتوبًا في التعليمات.
- **D → E**: أثر حذف كتلة المخطط من التعليمات نفسها (مع إزالة `jsonSchema`).
  النتيجة: recall 0% → 24.2%، والزمن 16.6 s → 7.5 s. هذا يؤكد أن **كتلة
  المخطط الطويلة** هي أحد العوائق، لا النموذج وحده.

## تفصيل الفئات (model فقط)

| الصف | CATEGORY | TP | FP | FN | Precision | Recall |
|---|---|---:|---:|---:|---:|---:|
| B | CONTACT | 3 | 10 | 7 | 23.1% | 30.0% |
| B | CREDENTIAL | 0 | 16 | 0 | 0.0% | — |
| B | DATE_OF_BIRTH | 1 | 18 | 1 | 5.3% | 50.0% |
| B | HEALTH | 0 | 0 | 15 | — | **0.0%** |
| B | LOCATION | 2 | 3 | 12 | 40.0% | 14.3% |
| B | PERSON_NAMED | 11 | 7 | 10 | 61.1% | 52.4% |
| C | CONTACT | 0 | 6 | 10 | 0.0% | 0.0% |
| C | HEALTH | 0 | 3 | 15 | 0.0% | **0.0%** |
| C | LOCATION | 1 | 0 | 13 | 100.0% | 7.1% |
| C | PERSON_NAMED | 4 | 3 | 17 | 57.1% | 19.0% |
| E | CONTACT | 0 | 6 | 10 | 0.0% | 0.0% |
| E | DATE_OF_BIRTH | 0 | 11 | 2 | 0.0% | 0.0% |
| E | HEALTH | 3 | 5 | 12 | 37.5% | 20.0% |
| E | LOCATION | 6 | 0 | 8 | 100.0% | 42.9% |
| E | PERSON_NAMED | 6 | 14 | 15 | 30.0% | 28.6% |

## تحليل الفشل

- **في C**: 54 من 66 استدعاءً انتهت بمهلة 20 s. سجل LiteRT-LM يبيّن
  `time-to-first-chunk (prefill)` بين 13 و16 ثانية عند تفعيل `jsonSchema`، ثم
  decode يستهلك ما بقي. أي أن معظم «الفشل» هنا هو **زمن**، لا رفض.
- **في D**: 29 ردًا لم يكن JSON صالحًا (`model-invalid-json`) و37 مهلة. النموذج
  يكتب شرحًا أو سياج كود بدل الكائن المطلوب.
- **في E**: 32 `invalid-json` و20 `model-ungrounded` (اقتباسات لا تطابق النص
  بعد التحقق) و13 فقط `model-structured`. أي أن التعليمات القصيرة تُنتج JSON
  أكثر، لكنها تُنتج أيضًا اقتباسات غير موجودة، ويرفضها `QuoteVerifier`.
- **في B**: 45 `model-ungrounded` مقابل 20 `model-structured` فقط؛ لذلك
  fail-closed مرتفع رغم أن النموذج «أجاب».
- **الهلوسة الفئوية**: أكبر FP في B هو `CREDENTIAL` (16) و`DATE_OF_BIRTH` (18)،
  وفي E هو `DATE_OF_BIRTH` (11) و`PERSON_NAMED` (14). النموذج يخلط بين
  «التاريخ» و«موعد» و«اسم» و«اعتماد».

## الصحة العربية

- القواعد الحتمية: `soft/HEALTH` = **13/13 (100% precision/recall)** على
  مجموعة التحقق في كل الصفوف، و**25/25** على مجموعة
  `health-arabic-darija.jsonl` الجديدة.
- النموذج: HEALTH recall = **0/15 في B وC**، و**3/15 (20%) في E**. أي أن
  الصحة العربية تبقى أضعف فئة حتى مع تعليمات قصيرة، بما يطابق تشخيص CLI
  السابق (اختبارات 4 و7).
- الخلاصة: الكاشف الموثوق للصحة العربية هو **القواعد**، لا النموذج 0.6B/1B.

## علاقة النتيجة برقم F1=79.3% المعلن في v0.3.0

رقم `F1=79.3%` في `PROMPT_OPTIMIZATION_v0.3.0.md` و`CHANGELOG [0.3.0]` قِيس
على:

- تعليمات **3 فئات فقط** (`PERSON, LOCATION, HEALTH`)، بلا كتلة مخطط،
- harness مختلف (`run_v3_eval.sh`) يستخرج JSON بـregex ويطبّق قائمة stopwords،
- تقييم **case-level** (وجود أي finding = نجاح)، لا span-exact.

لذلك **لا يصح اقتباسه كدقة مسار SDK الافتراضي**. المسار الفعلي (الصف C) يعطي
recall 8.1%، والمسار القصير span-exact (الصف E) يعطي 24.2%. الرقمان مختلفان
في طريقة القياس، لكن أياً منهما لا يقترب من 79.3% على هذه المجموعة.

## الخلاصة

1. **البوابة لم تُجتز** في أي صف: recall < 60%، precision < 80%،
   fail-closed > 5%، والزمن > 7 s للاستدعاء.
2. **استبدال النموذج بـgemma3-1b لم يُحسّن شيئًا** تحت مسار SDK الافتراضي؛
   كان أبطأ وأقل recall من Qwen3-0.6B (C مقابل B).
3. **`jsonSchema` + كتلة المخطط في النص** هما العائق المزدوج: إزالة أحدهما
   وحدها لا تكفي (D)، وإزالتهما معًا ترفع recall إلى 24.2% فقط (E).
4. **الصحة العربية** تُحل بالقواعد (100%)، لا بالنموذج (0–20%).
5. يبقى النموذج **تجريبيًا ومغلقًا افتراضيًا**، ولا يُعلن كاشفًا سياقيًا.

## إعادة الإنتاج

```bash
cd labs/model-probe

# A — baseline القديم (مسجّل مسبقًا)
A36_CORPUS=../../platform/sycore-guard/test/fixtures/holdout-evaluation.jsonl \
A36_MODEL=models/Qwen3-0.6B_dynamic_wi4b32_afp32.litertlm \
A36_OUT=results/holdout-live.jsonl \
A36_REPORT=results/holdout-live.md \
./tool/run_a36.sh

# B — Qwen + تعليمات v0.3.0
A36_CORPUS=../../platform/sycore-guard/test/fixtures/holdout-evaluation.jsonl \
A36_MODEL=models/Qwen3-0.6B_dynamic_wi4b32_afp32.litertlm \
A36_OUT=results/holdout-qwen-newprompt.jsonl \
A36_REPORT=results/holdout-qwen-newprompt.md \
./tool/run_a36.sh

# C — gemma3 + تعليمات v0.3.0 + jsonSchema
A36_CORPUS=../../platform/sycore-guard/test/fixtures/holdout-evaluation.jsonl \
A36_MODEL=models/gemma3-1b-it-int4.litertlm \
A36_OUT=results/holdout-gemma3-sdk.jsonl \
A36_REPORT=results/holdout-gemma3-sdk.md \
./tool/run_a36.sh

# D — gemma3 + تعليمات v0.3.0 بلا jsonSchema
A36_CORPUS=../../platform/sycore-guard/test/fixtures/holdout-evaluation.jsonl \
A36_MODEL=models/gemma3-1b-it-int4.litertlm \
A36_USE_JSON_SCHEMA=false \
A36_OUT=results/holdout-gemma3-noschema.jsonl \
A36_REPORT=results/holdout-gemma3-noschema.md \
./tool/run_a36.sh

# E — gemma3 + تعليمات قصيرة بلا كتلة مخطط، بلا jsonSchema
A36_CORPUS=../../platform/sycore-guard/test/fixtures/holdout-evaluation.jsonl \
A36_MODEL=models/gemma3-1b-it-int4.litertlm \
A36_USE_JSON_SCHEMA=false \
A36_INSTRUCTION_FILE=tool/instruction-short.txt \
A36_OUT=results/holdout-gemma3-shortprompt.jsonl \
A36_REPORT=results/holdout-gemma3-shortprompt.md \
./tool/run_a36.sh
```

## القيود

- المجموعة مُصنّعة وليست ميدانية، ولم تُراجع لغويًا من متحدثين مستقلين.
- القياس على CPU فقط (لا GPU/NPU)، وعلى ملفات المختبر لا ملف المثبّت الافتراضي
  (613,722,264 بايت).
- مهلة 20 s قد تُحتسب «فشلًا» لنموذج كان سينجح بعد 25 s؛ لكن الزمن نفسه يمنع
  اعتماده كاشفًا فوريًا، والبوابة تشترط نشره.
- التقييم span-exact صارم؛ قد تختلف الأرقام في تقييم case-level.
- الصف A مسجّل في commit سابق بتعليمات ما قبل v0.3.0؛ الصفوف B–E أُعيدت في
  نفس الجلسة بنفس harness.
