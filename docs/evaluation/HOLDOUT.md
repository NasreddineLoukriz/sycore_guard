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

### السرعة والذاكرة

| القياس | القيمة |
|---|---:|
| تحميل النموذج | 1762 ms |
| Warm-up | 2987 ms |
| استدعاءات النموذج | 66 |
| متوسط الاستدعاء | 4014 ms |
| p50 | 3802 ms |
| p95 | 5243 ms |
| أقصى استدعاء | 5841 ms |
| الزمن الكلي | 265.2 s |
| الإنتاجية | 0.25 حالة/ثانية |
| RSS قبل التحميل | 144 MiB |
| بعد التحميل | 724 MiB |
| بعد warm-up | 1087 MiB |
| الذروة | 1169 MiB |
| بعد الإغلاق | 651 MiB |

للمقارنة: القواعد وحدها على 80 حالة تُنجز في أجزاء من الثانية؛ الاستدعاء
النموذجي الواحد (~4.0 s) يكلّف آلاف أضعاف زمن القواعد.

## ماذا تعني النتيجة

1. **النموذج الحالي غير صالح ككاشف سياقي.** 0/62 على مجموعة لم يرها، بنفس
   سلوك A36 (رد فارغ). هذه ليست مشكلة عتبة: لا يوجد أي finding ليُعتبَر.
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
A36_CORPUS=../../platform/sycore-guard/test/fixtures/holdout-evaluation.jsonl \
A36_TITLE='Held-out live model run (baseline)' \
A36_OUT=results/holdout-live.jsonl \
A36_REPORT=results/holdout-live.md \
./tool/run_a36.sh
```

## القيود

- المجموعة مُصنّعة، لا ميدانية؛ يلزم تدقيق لغوي مستقل قبل v1.0.0.
- الملف المقاس 329 MiB هو ملف المختبر، وليس الملف الافتراضي للمثبّت
  (613,722,264 بايت) الذي لم يُقس.
- 14 حالة فيها formal invariant لا تصل إلى النموذج بحكم التصميم (A7/A13)،
  لذلك مقام model يتضمن 66 حالة فقط من حيث الاستدعاء.
- التقييم span-level صارم: أي اختلاف في الحدود يُحتسب FP وFN معاً.
