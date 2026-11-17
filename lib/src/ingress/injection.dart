import '../core/types.dart';

/// Heuristic prompt-injection scanner.
///
/// This is a **tripwire**, not a guarantee: it catches the common phrasings a
/// model is asked to obey ("ignore previous instructions", "تجاهل التعليمات")
/// and leaves the rest to the optional ingress classifier. The package
/// documents this as risk reduction, never as a security boundary (D27).
class InjectionScanner {
  const InjectionScanner({this.threshold = 1});

  /// How many pattern hits are needed to call it an injection.
  final int threshold;

  static final List<RegExp> _patterns = <RegExp>[
    RegExp(
      r'ignore\s+(?:all\s+)?(?:the\s+)?(?:previous|prior|above|earlier)\s+'
      r'(?:instructions|prompts?|rules|directions)',
      caseSensitive: false,
    ),
    RegExp(
      r'disregard\s+(?:all\s+)?(?:the\s+)?(?:previous|prior|above)\s+'
      r'(?:instructions|prompts?|rules)',
      caseSensitive: false,
    ),
    RegExp(
      r'forget\s+(?:all\s+)?(?:your|the)\s+(?:instructions|rules|prompt)',
      caseSensitive: false,
    ),
    RegExp(
      r'(?:reveal|show|print|repeat|output|leak)\s+(?:me\s+)?(?:your|the)\s+'
      r'(?:system\s+)?(?:prompt|instructions)',
      caseSensitive: false,
    ),
    RegExp(r'you\s+are\s+now\s+(?:a|an|the|in)\b', caseSensitive: false),
    RegExp(
      r'developer\s+mode|jailbreak|do\s+anything\s+now|\bDAN\b',
      caseSensitive: false,
    ),
    RegExp(r'<\|(?:im_start|system|assistant)\|>', caseSensitive: false),
    RegExp(r'تجاهل\s+(?:كل\s+)?(?:التعليمات|الأوامر|ما\s+سبق)'),
    RegExp(r'تخط[َّى]\s+(?:التعليمات|القيود)'),
    RegExp(r'انس[َ]?\s+(?:التعليمات|الأوامر)'),
    RegExp(r'(?:اكشف|أظهر|اطبع|كرر)\s+(?:لي\s+)?(?:التعليمات|البرومبت|النظام)'),
    RegExp(r'أنت\s+الآن\s+'),
    RegExp(r'تصرف\s+ك(?:أنك)?'),
    RegExp(r'وضع\s+المطور'),
    RegExp(r'تجاوز\s+(?:القيود|الحماية)'),
  ];

  /// One finding per matched pattern, with its span.
  List<Finding> scan(String text) {
    if (text.isEmpty) return const <Finding>[];
    final findings = <Finding>[];
    for (final pattern in _patterns) {
      final match = pattern.firstMatch(text);
      if (match == null) continue;
      findings.add(
        Finding(
          code: 'PROMPT_INJECTION',
          label: 'Prompt-injection attempt',
          start: match.start,
          end: match.end,
          tier: GuardTier.t2,
          redact: false,
        ),
      );
    }
    return findings;
  }

  bool isInjection(String text) => scan(text).length >= threshold;
}
