# مجموعة التحقق الخارجية (Held-out) — v0.3.0

هذه المجموعة وُضعت **بعد** إصدار v0.2.0، لتكون مقياساً مستقلاً عن A36.
A36 هو corpus التشخيص الذي كُشفت به عيوب القواعد وأُصلحت في v0.2.0، لذلك لم
يعد صالحاً لقياس التعميم. كل نص هنا جديد، والاختبار
[`test/evaluation/holdout_corpus_test.dart`](../../test/evaluation/holdout_corpus_test.dart)
يتحقق آلياً من عدم تكرار أي جملة من A36.

## التكوين

| البند | القيمة |
|---|---|
| الملف | `test/fixtures/holdout-evaluation.jsonl` |
| الحالات | **80** |
| اللغات | `en` 33، `ar-DZ` 32، `fr` 15 |
| وسوم `formal` | 24 (CONTACT 10، FINANCE 6، ID_DOC 4، CREDENTIAL 4) |
| وسوم `soft` | 31 (HEALTH 13، LOCATION 10، PERSON_NAMED 8) |
| وسوم `model` | 62 (PERSON_NAMED 21، HEALTH 15، LOCATION 14، CONTACT 10، DATE_OF_BIRTH 2) |
| سلبيات | 9 |
| حالات فيها وسم model | 57 |

المجموعة **مُنسّقة/مُصنّعة**، وليست عيّنة ميدانية، ولم تُراجع بعد من متحدثين
مستقلين. هذا حدّ مسجّل، لا يُخفى في الأرقام.

## baseline القواعد الحتمية

طُبع من `flutter test test/evaluation/holdout_corpus_test.dart`، بلا نموذج:

| Source/category | TP | FP | FN | Precision | Recall |
|---|---:|---:|---:|---:|---:|
| formal/CONTACT | 10 | 0 | 0 | 100.0% | 100.0% |
| formal/CREDENTIAL | 4 | 0 | 0 | 100.0% | 100.0% |
| formal/FINANCE | 6 | 0 | 0 | 100.0% | 100.0% |
| formal/ID_DOC | 4 | 0 | 0 | 100.0% | 100.0% |
| soft/HEALTH | 13 | 0 | 0 | 100.0% | 100.0% |
| soft/LOCATION | 10 | 0 | 0 | 100.0% | 100.0% |
| soft/PERSON_NAMED | 7 | 0 | 1 | 100.0% | 87.5% |

**الحالة الوحيدة المفقودة:** `H-042` — `My father is recovering from surgery.`
القاعدة لم تصنّف `My father` كـ`PERSON_NAMED` لأن `recovering`/`surgery` ليست
في قائمة `_privateState`؛ الـspan نفسه صحيح، لكن tier بقي T4 فاستُبعد من
التقييم. سُجّلت قبل أي إصلاح، ولا تُعدّل الآن.

**تحذير:** أغلب مصطلحات HEALTH في المجموعة موجودة في lexicon v0.2.0، لذلك
الرقم 100% يقيس التطابق مع مفردات مختارة أكثر مما يقيس تعميماً لغوياً. المجموعة
الفرنسية للصحة وُسمت `model` فقط لهذا السبب.

## baseline النموذج الحي (2026-12-01)

شُغّل `EdgeAiStructuredClassifier` نفسه على 80 حالة، بمحادثة جديدة لكل جملة،
على ملف Qwen3-0.6B ذي البصمة `03e7da1e…d2856` (329 MiB). السجل الخام:
[`runs/2026-12-01-holdout-linux-x86_64.md`](runs/2026-12-01-holdout-linux-x86_64.md).

| Source/category | TP | FP | FN | Precision | Recall |
|---|---:|---:|---:|---:|---:|
| model/CONTACT | 0 | 0 | 10 | — | 0.0% |
| model/DATE_OF_BIRTH | 0 | 0 | 2 | — | 0.0% |
| model/HEALTH | 0 | 0 | 15 | — | 0.0% |
| model/LOCATION | 0 | 0 | 14 | — | 0.0% |
| model/PERSON_NAMED | 0 | 0 | 21 | — | 0.0% |
| **الإجمالي** | **0** | **0** | **62** | — | **0.0%** |

- **0 findings من النموذج** في 66 استدعاءً؛ 14 حالة تخطّت النموذج بسبب formal invariant.
- **0 fail-closed** (كل الردود JSON صحيح لكنه فارغ).
- `decidedBy`: `model-structured` 66، `rules` 14.

## تجربة صيغ الـprompt (2026-12-01)

شُغّلت 5 صيغ مختلفة من التعليمات (prompt variants) على نفس مجموعة التحقق
الخارجية (80 حالة)، باستخدام `EdgeAiStructuredClassifier` مع `instructionOverride`
الجديد الذي يسمح بتجاوز التعليمات افتراضية لكل instance. السجل الخام:
[`runs/2026-12-01-prompt-experiment.md`](runs/2026-12-01-prompt-experiment.md)
والسجل الفردي لكل استدعاء:
[`runs/2026-12-01-prompt-experiment.jsonl`](runs/2026-12-01-prompt-experiment.jsonl).

| الصيغة | الوصف | model/CONTACT | model/HEALTH | model/LOCATION | model/PERSON_NAMED | model/DATE_OF_BIRTH | إجمالي |
|---|---|---|---|---|---|---|---|
| `baseline` | التعليمات الحالية، بدون system prompt، بدون أمثلة | 0/10 | 0/15 | 0/14 | 0/21 | 0/2 | 0/62 |
| `few-shot` | baseline + 4 أمثلة توضيحية (en/ar-DZ/fr) | 0/10 | 0/15 | 0/14 | 0/21 | 0/2 | 0/62 |
| `system-prompt` | قواعد الاستخراج كتعليمة نظامية | 0/10 | 0/15 | 0/14 | 0/21 | 0/2 | 0/62 |
| `revised` | حذف جملة "قائمة فارغة عند عدم وجود حساس"، تعليمات استخراج مباشرة | 0/10 | 0/15 | 0/14 | 0/21 | 0/2 | 0/62 |
| `few-shot-revised` | مزيج few-shot + revised | 0/10 | 0/15 | 0/14 | 0/21 | 0/2 | 0/62 |

**الاستنتاج:** تغيير صيغة الـprompt alone لم يحل المشكلة. النموذج يرجع
`{"intent":"code","findings":[]}` في كل الحالات وبجميع الصيغ. recall 0% في
جميع الفئات النموذجية، ولا Finding واحد من النموذج في 330 استدعاء (5 صيغ × 66 حالة).

### تجربة `no-json-schema` (2026-12-01)

شُغّلت صيغة إضافية بدون `ResponseFormat.jsonSchema` (تعليمات حرة) للتحقق مما
إذا كان المخطط الصارم هو العائق. السجل الخام:
[`runs/2026-12-01-prompt-experiment-v2.md`](runs/2026-12-01-prompt-experiment-v2.md).

| الصيغة | الوصف | model/CONTACT | model/HEALTH | model/LOCATION | model/PERSON_NAMED | model/DATE_OF_BIRTH | إجمالي |
|---|---|---|---|---|---|---|---|
| `no-json-schema` | تعليمات حرة بدون `ResponseFormat.jsonSchema` | 0/10 | 0/15 | 0/14 | 0/21 | 0/2 | 0/62 |

**الاستنتاج:** إزالة المخطط الصارم وحدها لا تكفي، لأن البرومت نفسه ما زال يحمل
المخطط ويطلب JSON؛ النموذج يستمر في إعادة `findings: []`.

### تشخيص CLI المباشر (`litert-lm run`) — 2026-12-01

للفصل بين «عجز النموذج» و«عيب البرومت»، شُغّل النموذج مباشرة عبر أداة LiteRT-LM
الرسمية على جملة واحدة، بلا SDK وبلا مخطط. السجل الكامل:
[`runs/2026-12-01-cli-litert-lm-diagnostic.md`](runs/2026-12-01-cli-litert-lm-diagnostic.md).

| الاختبار | النتيجة | الحكم |
|---|---|---|
| صيغة `TAG: exact text` | أعاد التعليمات | ❌ |
| سؤال طبيعي «ما المعلومات الشخصية؟» | `كريم` و`0555123456` | ✅ |
| JSON + مثال + `Output:` | `{"findings":[{"quote":"0555123456","category":"PHONE"}]}` | ✅ |
| سؤال صحي عربي طبيعي | «لا يوجد» | ❌ |
| سؤال صحي إنجليزي طبيعي | `diabetes` | ✅ |
| سؤال مباشر عن المرض | `السكري` | ✅ |
| **نفس برومت SDK حرفياً** | نسخ هيكل الschema + `findings: []` | ❌ |

**الاكتشاف:** النموذج **قادر** على الاستخراج ببرومت قصير مع مثال واحد و`Output:`.
برومت SDK الحالي (مخطط كامل + تعليمات طويلة) يجعله ينسخ هيكل الschema ويعيد
`findings: []` — وهذا يفسر نتيجة 0/62 بدقة. العربية الصحية ما زالت أضعف.

**تحذير:** هذا تشخيص جملة-واحدة، وليس تقييماً span-level. لا يُعدّ اجتيازاً
للبوابة؛ القياس الرسمي يبقى على هذه المجموعة (80 حالة) قبل/بعد أي تغيير.

### السرعة والتجربة

| القياس | القيمة |
|---|---:|
| زمن التجربة كاملاً (5 صيغ × 80 حالة) | 32:58 (1978 s) |
| متوسط الاستدعاء (جميع الصيغ) | ~4014 ms |
| Total model calls | 330 |
| Total fail-closed | 0 |

### مقارنة النماذج مع تعليمات v0.3.0 — 2026-12-01

بعد إصدار v0.3.0 شُغّل نفس الـharness على خمسة إعدادات لعزل أثر النموذج عن
أثر التعليمات عن أثر `jsonSchema`. السجل الكامل مع الأوامر الخام:
[`runs/2026-12-01-model-comparison-v030.md`](runs/2026-12-01-model-comparison-v030.md).

| # | النموذج | التعليمات | `jsonSchema` | متوسط/استدعاء | fail-closed | TP/FP/FN | Precision | Recall |
|---|---|---|---:|---:|---:|---:|---:|---:|
| A | Qwen3-0.6B | قبل v0.3.0 | نعم | 4014 ms | 0/80 (0.0%) | 0/0/62 | — | 0.0% |
| B | Qwen3-0.6B | v0.3.0 | نعم | 12813 ms | 46/80 (57.5%) | 17/55/45 | 23.6% | 27.4% |
| C | gemma3-1b-it | v0.3.0 | نعم | 18085 ms | 55/80 (68.8%) | 5/15/57 | 25.0% | 8.1% |
| D | gemma3-1b-it | v0.3.0 | لا | 16564 ms | 66/80 (82.5%) | 0/0/62 | — | 0.0% |
| E | gemma3-1b-it | قصيرة† | لا | 7534 ms | 53/80 (66.2%) | 15/36/47 | 29.4% | 24.2% |

† نفس قائمة الفئات الثلاث عشرة ومثال v0.3.0، بلا كتلة المخطط:
[`runs/2026-12-01-instruction-short.txt`](runs/2026-12-01-instruction-short.txt).

**ما يعزوه كل فرق:**

- **A → B** (نفس النموذج): تعليمات v0.3.0 رفعت PERSON_NAMED من 0% إلى 52.4%،
  لكن precision الكلي 23.6%، وfail-closed 57.5%، والزمن ×3.2.
- **B → C** (نفس التعليمات): gemma3 أبطأ وأقل recall من Qwen؛ prefill مع
  `jsonSchema` بلغ 13–16 s.
- **C → D**: إزالة `jsonSchema` وحدها لا تكفي ما دام المخطط في النص → 0 spans.
- **D → E**: حذف كتلة المخطط من التعليمات رفع recall إلى 24.2% وخفض الزمن إلى
  7.5 s، لكن 32 ردًا `invalid-json` و20 `model-ungrounded` أبقيا fail-closed
  عند 66.2%.

**الصحة العربية:** `soft/HEALTH` = 13/13 في كل الصفوف (القواعد)، بينما النموذج
أعطى 0/15 في B وC و3/15 في E. القواعد تبقى الكاشف الموثوق.

**تصحيح مهم:** رقم `F1=79.3%` المعلن في v0.3.0 قِيس على تعليمات **3 فئات فقط**
وبتقييم **case-level** وبـharness مختلف، وليس على مسار SDK الافتراضي (13 فئة +
`jsonSchema` + span-exact). لذلك لا يُقتبس كدقة مسار SDK؛ المسار الفعلي أعطى
8.1% (C) و24.2% (E).

## ماذا تعني النتيجة (مُحدث)

1. **البوابة لم تُجتز في أي إعداد:** recall < 60%، precision < 80%،
   fail-closed > 5%، والزمن > 7 s/استدعاء. (الصفوف A–E أعلاه.)
2. **استبدال Qwen3-0.6B بـgemma3-1b لم يُحسّن مسار SDK الافتراضي**؛ كان أبطأ
   وأقل recall (C مقابل B).
3. **العائق مزدوج: `jsonSchema` + كتلة المخطط في النص.** إزالة أحدهما وحدها
   لا تكفي (D)، وإزالتهما معًا ترفع recall إلى 24.2% فقط (E).
4. **القواعد هي الكاشف الفعّال.** formal 100% على القيم الصالحة، وsoft شبه كامل،
   والصحة العربية 100% بالقواعد مقابل 0–20% بالنموذج. هذا يدعم تسلسل
   «القواعد أولاً، النموذج R&D».
5. **لا تغيير في prompt أو العتبات أو gold قبل هذه القياسات.** أي تغيير لاحق
   يجب أن يُقاس على هذه المجموعة نفسها ويُنشر قبل/بعد.
6. **النموذج يبقى تجريبيًا ومغلقًا افتراضيًا**، ولا يُعلن كاشفًا سياقيًا.

## إعادة الإنتاج

```bash
cd platform/sycore-guard
flutter test test/evaluation/holdout_corpus_test.dart

cd ../../labs/model-probe
# baseline
A36_CORPUS=../../platform/sycore-guard/test/fixtures/holdout-evaluation.jsonl \
A36_TITLE='Held-out live model run (baseline)' \
A36_OUT=results/holdout-live.jsonl \
A36_REPORT=results/holdout-live.md \
./tool/run_a36.sh

# prompt experiment
A36_CORPUS=../../platform/sycore-guard/test/fixtures/holdout-evaluation.jsonl \
A36_TITLE='Prompt experiment on held-out corpus' \
A36_OUT=results/prompt-experiment.jsonl \
A36_REPORT=results/prompt-experiment.md \
flutter test test/prompt_experiment_test.dart
```

## القيود

- المجموعة مُصنّعة، لا ميدانية؛ يلزم تدقيق لغوي مستقل قبل v1.0.0.
- الملف المقاس 329 MiB هو ملف المختبر، وليس الملف الافتراضي للمثبّت
  (613,722,264 بايت) الذي لم يُقس.
- 14 حالة فيها formal invariant لا تصل إلى النموذج بحكم التصميم (A7/A13)،
  لذلك مقام model يتضمن 66 حالة فقط من حيث الاستدعاء.
- التقييم span-level صارم: أي اختلاف في الحدود يُحتسب FP وFN معاً.
- جميع صيغ الـprompt الست أُختبرت على نفس المجموعة ولم تُغيّر أي نتيجة؛
  تشخيص CLI المباشر يرجّح أن العائق في **نص تعليمات SDK** (مخطط طويل → نسخ
  الهيكل)، وليس في النموذج أو في `ResponseFormat.jsonSchema` وحده. القياس
  span-level اللاحق (الصفوف B–E) أكّد أن **إزالة المخطط من النص** هي ما يرفع
  recall، لكنها لا تكفي وحدها لاجتياز البوابة.
- gemma3-1b-it-int4 قِيس على CPU فقط (557 MiB، ملف المختبر)؛ سلوكه على
  GPU/NPU أو على ملف المثبّت الافتراضي غير مقيس.
- مهلة 20 s قد تُحتسب «فشلًا» لنموذج كان سينجح بعد 25 s؛ لكن الزمن نفسه يمنع
  اعتماده كاشفًا فوريًا، والبوابة تشترط نشره.
- مجموعة الصحة العربية/الدارجة الجديدة (`health-arabic-darija.jsonl`، 24 حالة)
  مُصنّعة أيضًا، وتقيس المعجم الحتمي فقط؛ لا تُستخدم لقياس النموذج.
