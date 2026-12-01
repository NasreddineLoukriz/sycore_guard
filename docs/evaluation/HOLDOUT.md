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

## ماذا تعني النتيجة (مُحدث)

1. **برومت SDK هو العائق المباشر، لا النموذج.** على SDK: 0/62 مع كل الصيغ.
   لكن `litert-lm run` المباشر يثبت أن النموذج يستخرج الاسم والهاتف والمرض
   ببرومت قصير + مثال واحد + `Output:`، وينسخ هيكل الschema ويعيد `findings: []`
   عند استخدام برومت SDK. الإصلاح المتوقع: تعليمات قصيرة + مثال، ثم قياس.
2. **القواعد هي الكاشف الفعّال.** formal 100% على القيم الصالحة، وsoft شبه كامل.
   هذا يدعم تسلسل «القواعد أولاً، النموذج R&D».
3. **البوابة المُعلنة مسبقاً في `docs/07` لم تُجتز:**
   recall ≥ 60% (المقاس 0%)، precision ≥ 80% (غير معرّفة)، fail-closed ≤ 5%
   (المقاس 0%، لكنه لا يكفي وحده).
4. **لا تغيير في prompt أو العتبات أو gold قبل هذا القياس.** أي تغيير لاحق
   يجب أن يُقاس على هذه المجموعة نفسها ويُنشر قبل/بعد.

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
  الهيكل)، وليس في النموذج أو في `ResponseFormat.jsonSchema` وحده. هذا فرضية
  مدعومة بجملة واحدة لكل اختبار، وتنتظر قياساً span-level على 80 حالة.
