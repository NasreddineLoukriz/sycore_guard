# مخطط السلوك — `guard-pipeline.drawio`

هذا الملف **مواصفة سلوك**، لا رسمًا توضيحيًا. كل عقدة فيه تقول ما ينفّذه الكود
فعلاً، وما هي حالته: منفّذ ومُقاس، أم تجريبي ومعطّل، أم فجوة معلنة.

- **الملف:** [`guard-pipeline.drawio`](guard-pipeline.drawio)
- **الإصدار المرجعي:** v0.3.0
- **الاختبار الحارس:** [`test/docs/behavior_diagram_test.dart`](../../test/docs/behavior_diagram_test.dart)

## كيف تفتحه

- تطبيق [draw.io desktop](https://github.com/jgraph/drawio-desktop/releases)، أو
- [app.diagrams.net](https://app.diagrams.net) ← `File → Open From → Device`، أو
- إضافة VS Code: `hediet.vscode-drawio` (تُحرّر الملف داخل المحرّر).

الملف XML عادي، لذا يمكن مراجعته في `git diff` أيضًا.

## الصفحات

| الصفحة | ماذا تحدّد | المرجع في الكود |
|---|---|---|
| `01-egress-behavior` | ترتيب المراحل، شروط التوقف، وكل مخرجات `GuardAction` | `lib/src/egress/egress_pipeline.dart` |
| `02-arbiter-rules` | قواعد A17 بالترتيب، والفرق بين المنفّذ والموثّق فقط | `lib/src/core/arbiter.dart` |
| `03-model-path` | مسار الاستخراج المنظم، `QuoteVerifier`، وبوابة النموذج وأرقامها | `lib/src/classifier/structured_llm_classifier.dart`، `docs/evaluation/HOLDOUT.md` |
| `04-contract-matrix` | الفئة × المصدر × أقصى إجراء، وخريطة `reasonCode → action`، والفجوات | `lib/src/core/categories.dart`، `lib/src/core/types.dart` |
| `05-end-to-end` | موقع الحارس من النموذج السحابي ودورة الموافقة والاسترجاع | `lib/src/sycore_guard.dart`، `lib/src/guard/guard_transport.dart` |

## دلالة الألوان

| اللون | المعنى |
|---|---|
| أزرق | خطوة منفّذة ومُقاسة |
| أخضر | مخرج `allow` أو مسار آمن |
| أحمر | `block` أو فجوة/سلوك غير منفّذ (متقطّع) |
| أصفر | قرار/شرط |
| بنفسجي | المحكّم (`Arbiter`) |
| برتقالي متقطّع | تجريبي، معطّل افتراضيًا |

## قاعدة التزامن (إلزامية)

أي تغيير في السلوك يستلزم، في **نفس الـPR**:

1. تعديل الكود،
2. تعديل الصفحة المعنية في هذا الملف،
3. تحديث سطر العقد في تعليق XML أعلى الملف إن تغيّر enum أو القواعد،
4. تشغيل `flutter test test/docs/behavior_diagram_test.dart`.

الاختبار يفشل عند:

- إضافة `GuardAction` أو `GuardReason` بلا إعلان في المخطط،
- تحوّل رمز سبب من غير المستخدم إلى المستخدم (أو العكس) بلا تحديث السطر،
- حذف/إضافة صفحة بلا تحديث قائمة `pages`،
- تكرار `id` خلية أو edge يشير إلى خلية غير موجودة بعد تحرير يدوي.

## ما لا يفعله هذا الملف

- **لا يفعّل** أي خيار في وقت التشغيل: لا feature flags ولا قراءة XML من الـSDK.
- **لا يستبدل** الاختبارات: الأرقام في صفحة 03 منقولة من
  [`docs/evaluation/HOLDOUT.md`](../evaluation/HOLDOUT.md)، ومصدر الحقيقة للقياس
  هو سجل التشغيل الخام.
- **لا يخفي الفجوات:** A17.6 وA17.8 معلّنان كغير منفّذين، و`reasonCode` في
  ingress معلن كغير مضبوط. لا تُوصف هذه بأنها تعمل في عرض أو توثيق قبل وجود
  اختبار يثبتها.

## مراجع مرتبطة

- [`docs/06-قرارات-المحكّم.md`](../06-قرارات-المحكّم.md) — قرارات A1…A42.
- [`docs/03-السياسة-والبيانات.md`](../03-السياسة-والبيانات.md) — جدول الطبقات.
- [`docs/08-بروتوكول-الإصدارات.md`](../08-بروتوكول-الإصدارات.md) — متى يكون
  التغيير patch ومتى يكون minor.
