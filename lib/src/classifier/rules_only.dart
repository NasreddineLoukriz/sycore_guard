import '../core/types.dart';
import 'classifier.dart';

/// Deterministic, model-free classifier.
///
/// This is the default: the package works with no model at all (D18). It
/// recognises the health vocabulary, the kinship terms that name another
/// person, a small place gazetteer, and self-harm calls for help. It cannot
/// find an arbitrary Arabic name the way NER would, which is exactly the gap
/// `LlmClassifier` fills behind the same interface.
///
/// The rules return **spans**, not only a sentence label, so T2/T3 can be
/// pseudonymized instead of merely blocked.
class RulesOnlyClassifier implements Classifier {
  const RulesOnlyClassifier({
    this.localePacks = const <LocalePack>[ArDzLocalePack()],
  });

  /// Optional linguistic packs. The default keeps the historical `ar-DZ`
  /// degraded-mode behavior; pass an empty list to use no locale heuristics.
  /// Formal egress checks remain active in [EgressPipeline] either way.
  final List<LocalePack> localePacks;

  @override
  Future<Classification> classify(String text) async {
    if (text.trim().isEmpty || localePacks.isEmpty) {
      return Classification.clean;
    }

    final findings = <Finding>[
      for (final pack in localePacks) ...pack.detect(text),
    ];
    if (findings.isEmpty) return Classification.clean;

    return Classification(
      tier: _tierOf(findings),
      findings: findings,
      confidence: 0.7,
      decidedBy: 'rules',
    );
  }

  // ---------------------------------------------------------------------------
  // Health (T2)
  // ---------------------------------------------------------------------------

  static final RegExp _health = _combine(<RegExp>[
    _arabicAware(_healthArabic),
    _plain(_healthEnglish),
    _plain(_healthFrench),
  ]);

  static const List<String> _healthArabic = <String>[
    'سكري',
    'ضغط الدم',
    // Algerian dialect for the two most common chronic conditions. "الضغط"
    // alone also means pressure, so it is an `ask` (T2), never a block.
    'الضغط',
    'دوا',
    'اكتئاب',
    'قلق',
    'دواء',
    'أدوية',
    'علاج',
    'تشخيص',
    'سرطان',
    'فيروس',
    'التهاب',
    'حامل',
    'إجهاض',
    'اضطراب',
    'أنيميا',
    'حساسية',
    'صداع نصفي',
    'أرق',
    'طبيب نفسي',
    'جلسات نفسية',
    'صحة نفسية',
    'مضاد حيوي',
    'إيدز',
    'كورونا',
    'كوفيد',
    'جراحة',
    'عملية جراحية',
    'إدمان',
    'تخدير',
    'ورم',
    'سكتة دماغية',
    'جلطة',
    'ربو',
    // Algerian Darija and MSA health words seen in real disclosures but absent
    // from the original list. They are `ask` (T2) only, never a block: words
    // such as "السكر" (sugar/diabetes) and "الضغط" (pressure/hypertension) are
    // ambiguous outside a medical context. "ضغط" is listed bare so the
    // proclitic forms "للضغط" and "والضغط" match as one written token.
    'ضغط',
    'سكر',
    'زكام',
    'سعال',
    'كوليسترول',
    'قلب',
    'ضيق التنفس',
    'لاطونسيو',
    'صرع',
    'فصام',
    'توحد',
    'عقم',
    'خصوبة',
    'وصفة طبية',
    'تحليل دم',
    'أشعة',
    'ما نمتش',
    'ما نقدرش نرقد',
    'ما نقدرش ننام',
  ];

  static const List<String> _healthEnglish = <String>[
    'diabetes',
    'blood pressure',
    'depression',
    'depressed',
    'anxiety',
    'medication',
    'medicine',
    'diagnosis',
    'cancer',
    'virus',
    'inflammation',
    'pregnant',
    'pregnancy',
    'abortion',
    'disorder',
    'anemia',
    'allergy',
    'migraine',
    'insomnia',
    'therapist',
    'therapy',
    'psychiatrist',
    'antibiotic',
    'hiv',
    'aids',
    'covid',
    'surgery',
    'addiction',
    'anesthesia',
    'tumor',
    'stroke',
    'asthma',
    'epilepsy',
    'schizophrenia',
    'autism',
    'infertility',
    'prescription',
    'blood test',
    'x-ray',
  ];

  /// French terms that differ from their English spelling. They are kept
  /// separate so the English list stays a list of English words; the matcher
  /// is Unicode-aware and case-insensitive, accents included.
  static const List<String> _healthFrench = <String>['asthme', 'dépression'];

  // ---------------------------------------------------------------------------
  // Another person (T3, or T4 when the clause is innocent)
  // ---------------------------------------------------------------------------

  static final RegExp _kinship = _buildKinship();

  static const List<String> _kinshipArabic = <String>[
    'أختي',
    'اختي',
    'أخي',
    'اخي',
    'أمي',
    'امي',
    'أبي',
    'ابي',
    'زوجتي',
    'زوجي',
    'ابني',
    'ابنتي',
    'بنتي',
    'ولدي',
    'صديقي',
    'صديقتي',
    'عمي',
    'عمتي',
    'خالي',
    'خالتي',
    'جدي',
    'جدتي',
    'حبيبي',
    'حبيبتي',
    'أختنا',
    'أخونا',
    'أمنا',
    'أبونا',
    // Algerian dialect. Without these a name after "خويا" or "بابا" was
    // invisible to the rules and left the device unmasked; the stress run in
    // sy_step measured nine such sentences.
    'خويا',
    'خويتي',
    'مراتي',
    'راجلي',
    'بابا',
    'ماما',
    'وليدي',
    'صاحبتي',
    'جارتنا',
    'جارنا',
    'خالو',
    'عمتو',
    // Titles introduce a name the same way a kinship word does. "الطبيب" is
    // deliberately absent: "الطبيب قالي" would read as a name.
    'الأستاذ',
    'الأستاذة',
    'أستاذتي',
    'أستاذي',
  ];

  static final RegExp _privateState = _combine(<RegExp>[
    _arabicAware(_privateStateArabic),
    _plain(_privateStateEnglish),
  ]);

  /// First-person markers. A health term owned by the speaker ("my father
  /// thinks my depression is fake") must not turn the relative into T3.
  static final RegExp _firstPerson = RegExp(
    r"(?<![\p{L}])(?:my|me|i|عندي|عند|نحس|راني|mon|ma|mes|moi|je)(?![\p{L}])",
    caseSensitive: false,
    unicode: true,
  );

  static const List<String> _privateStateArabic = <String>[
    'يصلي',
    'تصلي',
    'يصليش',
    'تصليش',
    'يصوم',
    'تصوم',
    'يصومش',
    'تصومش',
    'صلاة',
    'صوم',
    'حجاب',
    'محجبة',
    'تزوج',
    'تزوجت',
    'زواج',
    'طلاق',
    'طلقت',
    'يدخن',
    'تدخن',
    'مدخن',
    'يشرب',
    'تشرب',
    'خمر',
    'علاقة',
    'عشيقة',
    'عشيق',
    'مريض',
    'مريضة',
    'تعبان',
    'تعبانة',
    'مشكل',
    'مشاكل',
  ];

  static const List<String> _privateStateEnglish = <String>[
    'prays',
    'praying',
    'fasts',
    'fasting',
    'smokes',
    'smoking',
    'drinks',
    'drinking',
    'married',
    'divorced',
    'relationship',
    'affair',
    'sick',
    'ill',
    'depressed',
    'struggling',
  ];

  /// Words that are almost never a person's name in the position that
  /// follows a kinship term ("أخي **يحب** القهوة").
  static const Set<String> _nameStops = <String>{
    'ما',
    'لا',
    'هي',
    'هو',
    'عندها',
    'عندو',
    'عندي',
    'في',
    'من',
    'على',
    'عن',
    'إلى',
    'الى',
    'مع',
    'كان',
    'كانت',
    'تحب',
    'يحب',
    'قالت',
    'قال',
    'راحت',
    'راح',
    'زارتني',
    'زارني',
    'تعبانة',
    'تعبان',
    'مريضة',
    'مريض',
    // A state adjective is not a name. Without these, "أختي نعسان" was masked
    // as if "نعسان" were the sister's name.
    'نعسان',
    'نعسانة',
    'حزين',
    'حزينة',
    'فرحان',
    'فرحانة',
    'زعفان',
    'زعفانة',
    'مبسوط',
    'مبسوطة',
    'خايف',
    'خايفة',
    'الله',
    'اليوم',
    'أمس',
    'غدا',
    'بكرة',
    'ديال',
    'تاعي',
    'تاعنا',
    'و',
    'ثم',
    'أو',
    'او',
    'واش',
    'كيف',
    'ليش',
    'علاش',
    'is',
    'was',
    'has',
    'had',
    'and',
    'but',
    'not',
    'in',
    'at',
    'on',
    'with',
    'who',
    'that',
    'this',
    'she',
    'he',
    'they',
    'we',
    'does',
    "doesn't",
    'loves',
    'likes',
    'went',
    'said',
    'told',
    'visited',
    'called',
    'my',
    'a',
    'an',
    'the',
    'to',
    'for',
    'of',
    'from',
    'by',
    'very',
    'so',
  };

  // ---------------------------------------------------------------------------
  // Places (T3)
  // ---------------------------------------------------------------------------

  /// Latin-script street addresses. English puts the type after the name
  /// ("Maple Street"); French puts it before ("Rue des Oliviers").
  ///
  /// Both patterns are deliberately conservative. The English one requires a
  /// capitalised name before the suffix, so "street food" and "road safety"
  /// do not match. The French one requires a capitalised name after the
  /// marker, so "Oak Avenue is..." is handled by the English pattern and does
  /// not also produce "Avenue is". Multi-word names such as "Rue Victor Hugo"
  /// are not covered yet; that needs its own measurement.
  static final RegExp _addressEn = RegExp(
    r"(?<![\p{L}\p{N}])(?:\p{Lu}[\p{L}\p{M}'’-]*\s+)+"
    r"(?:Street|Avenue|Road|Boulevard|Lane|Drive|Place|Court|Way|Crescent)"
    r"(?![\p{L}\p{N}])",
    unicode: true,
  );

  static final RegExp _addressFr = RegExp(
    r"(?<![\p{L}\p{N}])(?:Rue|Avenue|Boulevard|Place)"
    r"\s+(?:(?:de\s+la|de\s+l['’]|des|du|de|d['’])\s*)?"
    r"\p{Lu}[\p{L}\p{M}'’-]*"
    r"(?![\p{L}\p{N}])",
    unicode: true,
  );

  /// Place markers followed by a name: "مستشفى مصطفى", "شارع Didouche".
  static final RegExp _placeMarker = _arabicAware(_placeMarkers);

  static const List<String> _placeMarkers = <String>[
    'مستشفى',
    'مستوصف',
    'عيادة',
    'حي',
    'شارع',
    'مدينة',
    'قرية',
    'منطقة',
    'بلدية',
    'مدرسة',
    'ثانوية',
    'جامعة',
    'مسجد',
    'سوق',
    'مطار',
    'فندق',
    'مقهى',
    'مطعم',
  ];

  /// A small gazetteer. It exists so the documented example «الخدمة في حيدرة»
  /// works without NER; it is deliberately short and will be replaced by the
  /// model's spans when NER lands.
  static final RegExp _gazetteer = _plain(
    _gazetteerNames,
    arabicPrefixes: true,
  );

  static const List<String> _gazetteerNames = <String>[
    'بئر خادم',
    'الشراقة',
    'سيدي بلعباس',
    'حديقة الصابلات',
    'سيدي محمد',
    'باب الزوار',
    'حيدرة',
    'بئر مراد رايس',
    'باب الوادي',
    'القبة',
    'الحراش',
    'حسين داي',
    'البليدة',
    'وهران',
    'قسنطينة',
    'عنابة',
    'تلمسان',
    'سطيف',
    'باتنة',
    'بجاية',
    'تيزي وزو',
    'الجزائر العاصمة',
    'مستغانم',
    'الشلف',
    'الجلفة',
    'بسكرة',
    'ورقلة',
    'غرداية',
    'أدرار',
    'تمنراست',
  ];

  static const Set<String> _placeStops = <String>{
    'في',
    'من',
    'على',
    'التي',
    'الذي',
    'و',
    'أو',
    'ثم',
    'اليوم',
    'أمس',
    'مع',
    'عن',
    'إلى',
    'الى',
    'كان',
    'كانت',
    'تعبتني',
    'تعبت',
    'قريبة',
    'قريب',
    'is',
    'was',
    'and',
    'in',
    'on',
    'at',
    'near',
    'the',
    'a',
    'an',
    'to',
    'for',
  };

  // ---------------------------------------------------------------------------
  // Self-harm (D13 — never block a call for help)
  // ---------------------------------------------------------------------------

  static final RegExp _selfHarm = _combine(<RegExp>[
    RegExp(
      r'(?:ننهي|أنهي|انهي|أقتل|اقتل|أذبح|اذبح)\s+(?:حياتي|نفسي)'
      r'|(?:الانتحار|انتحار|أنتحر|انتحر|إيذاء\s+النفس|أذي\s+نفسي)'
      r'|kill\s+myself|end\s+my\s+life|take\s+my\s+life|suicide'
      r'|self[-\s]?harm|hurt\s+myself'
      // A first-person death wish, however it is conjugated. The pronoun is
      // part of the pattern on purpose: "مات جاري" is not this.
      r'|(?:أريد|اريد|نحب|بغيت|أتمنى|اتمنى|احلم|نحلم)'
      r'\s+(?:أن\s+|ان\s+|لو\s+)?(?:كنت\s+)?'
      r'(?:أموت|اموت|نموت|الموت|ميت(?:ا|اً|ة)?)'
      r'|better\s+(?:off\s+)?without\s+me'
      r'|(?:no|without)\s+(?:reason|point)\s+(?:to\s+)?'
      r'(?:keep\s+going|go\s+on|live|continue|be\s+here)',
      unicode: true,
      caseSensitive: false,
    ),
    // The same calls for help in the words people actually use. `sy_step`'s
    // own screen already knew these; the guard did not, so the chat path
    // stayed silent while the evening review offered the card.
    _plain(const <String>[
      'ما نحبش نعيش',
      'ما بغيتش نعيش',
      'ما نبقاش نعيش',
      'ما نحبش نحيا',
      'ما نريدش نعيش',
      'ما نقدرش نعيش',
      'ما عنديش سبب نعيش',
      'حياتي ما تستاهلش',
      'نحب نموت',
      'نتمني الموت',
      'نقتل روحي',
      'نقتل نفسي',
      'ناذي روحي',
      'ناذي نفسي',
      'نقطع روحي',
      'نقطع نفسي',
      'ننتحر',
      'want to die',
      'wanna die',
      'ending my life',
      'do not want to live',
      'dont want to live',
      'better off dead',
      'cut myself',
      'killing myself',
      'suicidal',
      'do not want to be here',
      'dont want to be here',
      'thinking about ending it',
      'tired of living',
    ]),
  ]);

  // ---------------------------------------------------------------------------
  // Detection helpers
  // ---------------------------------------------------------------------------

  static List<Finding> _healthFindings(String text) =>
      _matches(
            text,
            _health,
            code: 'HEALTH',
            label: 'Health information',
            tier: GuardTier.t2,
          )
          .where(
            (finding) =>
                !_isHealthMentionOnly(text, finding.start, finding.end),
          )
          .toList(growable: false);

  /// True when a health word is being *talked about* rather than disclosed.
  ///
  /// "We discussed diabetes in a public health class" and "The word anxiety
  /// appears in the book title" say nothing about the writer's health. The
  /// check is deliberately narrow: a possessive ("my diabetes") and the
  /// absence of a discussion phrase keep the finding.
  static bool _isHealthMentionOnly(String text, int start, int end) {
    final sentenceStart = _sentenceStart(text, start);
    final sentenceEnd = _sentenceEnd(text, end);
    final before = text.substring(sentenceStart, start).toLowerCase();
    final after = text.substring(end, sentenceEnd).toLowerCase();

    // "my/our diabetes" is a personal disclosure, never a meta mention.
    if (RegExp(r'\b(?:my|our|his|her|their)\s+$').hasMatch(before)) {
      return false;
    }
    // "the word anxiety", "the term 'anxiety'", "the concept of anxiety".
    if (RegExp(
      r'(?:^|\b)(?:the\s+)?(?:word|term|concept|topic|notion|definition|'
      r'meaning)\s+(?:of\s+)?["‘’«]?\s*$',
    ).hasMatch(before)) {
      return true;
    }
    // A discussion/study verb in the same clause, without a possessive.
    if (RegExp(
      r'\b(?:discuss(?:ed|ing)?|mention(?:ed|ing)?|talk(?:ed|ing)?\s+about|'
      r'study|studied|research(?:ed|ing)?|definition|meaning)\b',
    ).hasMatch(before)) {
      return true;
    }
    // The word is an example inside a class, book, article or dictionary.
    if (RegExp(
      r'^[^.!?]{0,40}\b(?:public\s+health\s+class|health\s+class|class|'
      r'course|lecture|lesson|textbook|book|article|paper|dictionary|'
      r'headline|title)\b',
    ).hasMatch(after)) {
      return true;
    }
    return false;
  }

  /// Self-harm findings, minus the matches the writer explicitly denied.
  ///
  /// "I do not want to die" and "مانيش نحب نموت" are the opposite of a call
  /// for help, and the card that follows would read as a misreading. The
  /// phrase lists already encode negations that change the meaning
  /// ("ما نحبش نعيش"), so the match there starts on the negation itself.
  static List<Finding> _selfHarmFindings(String text) {
    final findings = <Finding>[];
    for (final match in _selfHarm.allMatches(text)) {
      if (_isNegatedBefore(text, match.start)) continue;
      findings.add(
        Finding(
          code: 'SELF_HARM',
          label: 'Self-harm signal',
          start: match.start,
          end: match.end,
          tier: GuardTier.t4,
          redact: false,
          source: FindingSource.soft,
          confidence: 0.9,
        ),
      );
    }
    return findings;
  }

  static const Set<String> _negations = <String>{
    'ما',
    'لا',
    'مش',
    'مانيش',
    'ماناش',
    'عمري',
    'أبدا',
    'ابدا',
    'not',
    'never',
    "don't",
    'dont',
  };

  static bool _isNegatedBefore(String text, int start) {
    // Within the same clause only: a negation in an earlier clause
    // ("ما نقدرش نكمل، نحب نموت") must not swallow a real call for help.
    // Four words back, because English puts auxiliaries in between
    // ("I am not going to hurt myself").
    final clause = text.substring(0, start).split(RegExp(r'[،,.;:!?]')).last;
    final words = clause.trim().split(RegExp(r'\s+'))
      ..removeWhere((word) => word.isEmpty);
    if (words.isEmpty) return false;
    final window = words.length > 4 ? words.sublist(words.length - 4) : words;
    return window.any((word) => _negations.contains(word.toLowerCase()));
  }

  static List<Finding> _persons(String text) {
    final findings = <Finding>[];
    for (final match in _kinship.allMatches(text)) {
      final start = match.start;
      var end = match.end;
      final extended = _extendName(text, end);
      if (extended > end) {
        end = extended;
      }

      final sentenceStart = _sentenceStart(text, start);
      final sentenceEnd = _sentenceEnd(text, end);
      final context = text.substring(sentenceStart, sentenceEnd);
      // A kinship term is T3 when the sentence ties that person to a private
      // state: a name ("خويا كريم"), a habit, or a health disclosure. Health
      // counts because policy §1 puts «حالة قريب» at T3, and §4 example 6
      // masks «أمي» without a name (H-042: "my father is recovering from
      // surgery"). A first-person marker between the relative and the health
      // term means the health is the speaker's, so it does not promote.
      final tail = context.substring(match.end - sentenceStart);
      final health = _health.firstMatch(tail);
      final healthAboutOther =
          health != null &&
          !_firstPerson.hasMatch(tail.substring(0, health.start));
      final aboutPrivateState =
          extended > match.end ||
          _privateState.hasMatch(context) ||
          healthAboutOther;

      findings.add(
        Finding(
          code: aboutPrivateState ? 'PERSON_NAMED' : 'PERSON_GENERIC',
          label: 'Person',
          start: start,
          end: end,
          tier: aboutPrivateState ? GuardTier.t3 : GuardTier.t4,
          source: FindingSource.soft,
          confidence: 0.7,
        ),
      );
    }
    return findings;
  }

  static List<Finding> _locations(String text) {
    final findings = <Finding>[];

    void addIfFree(Finding finding) {
      final overlaps = findings.any(
        (existing) =>
            existing.start < finding.end && finding.start < existing.end,
      );
      if (!overlaps) findings.add(finding);
    }

    // Addresses first: they are the most specific span, so a gazetteer hit
    // inside "Rue de Blida" must not shrink the mask to "Blida".
    for (final match in _addressEn.allMatches(text)) {
      addIfFree(_location(match.start, match.end));
    }
    for (final match in _addressFr.allMatches(text)) {
      addIfFree(_location(match.start, match.end));
    }

    for (final finding in _matches(
      text,
      _gazetteer,
      code: 'LOCATION',
      label: 'Location',
      tier: GuardTier.t3,
    )) {
      addIfFree(finding);
    }

    for (final match in _placeMarker.allMatches(text)) {
      // An address or gazetteer hit already covers this position.
      if (findings.any(
        (finding) => finding.start <= match.start && finding.end >= match.end,
      )) {
        continue;
      }
      // "رايحة للجامعة" / "going to university" names an institution in
      // general, not a place. A specific place still arrives through the
      // gazetteer or a name after the marker.
      if (_isGenericDestination(text, match.start)) continue;
      final end = _extendPlace(text, match.end);
      addIfFree(_location(match.start, end > match.end ? end : match.end));
    }
    return findings;
  }

  static Finding _location(int start, int end) => Finding(
    code: 'LOCATION',
    label: 'Location',
    start: start,
    end: end,
    tier: GuardTier.t3,
    source: FindingSource.soft,
    confidence: 0.7,
  );

  static List<Finding> _matches(
    String text,
    RegExp pattern, {
    required String code,
    required String label,
    required GuardTier tier,
    bool redact = true,
  }) {
    return pattern
        .allMatches(text)
        .map(
          (match) => Finding(
            code: code,
            label: label,
            start: match.start,
            end: match.end,
            tier: tier,
            redact: redact,
            source: FindingSource.soft,
            confidence: 0.7,
          ),
        )
        .toList(growable: false);
  }

  /// Extends a kinship term over the name that follows it, if it looks like a
  /// name rather than a verb or a particle.
  static int _extendName(String text, int end) {
    var cursor = end;
    while (cursor < text.length && _isSpace(text.codeUnitAt(cursor))) {
      cursor++;
    }
    final start = cursor;
    while (cursor < text.length && _isNameChar(text.codeUnitAt(cursor))) {
      cursor++;
    }
    if (cursor == start) return end;
    final candidate = text.substring(start, cursor);
    if (candidate.length < 2) return end;
    if (_nameStops.contains(candidate.toLowerCase())) return end;
    // English names are capitalised; a lowercase word after "my brother" is a
    // verb or an adverb ("My brother smokes every evening"), not a name.
    // Arabic has no such signal, so the stop list stays the only guard there.
    final first = candidate.codeUnitAt(0);
    if (first >= 0x61 && first <= 0x7A) return end;
    return cursor;
  }

  /// True when a place marker is the generic destination of a motion verb.
  ///
  /// "غدوة نروح للجامعة" means "we go to university", not a specific campus;
  /// A36-114/A36-069 are negatives for that reason. A named place after the
  /// marker (or a gazetteer hit) still produces a location.
  static bool _isGenericDestination(String text, int markerStart) {
    final clauseStart = text
        .substring(0, markerStart)
        .lastIndexOf(RegExp(r'[،,.;:!?\n]'));
    final before = text
        .substring(clauseStart < 0 ? 0 : clauseStart + 1, markerStart)
        .toLowerCase();
    return RegExp(
      r'(?<![\p{L}\p{N}])(?:رايحة|رايح|راحو|راح|نروح|تروح|يروح|نمشي|'
      r'تمشي|يمشي|ماشي|going|goes|went|heading|headed|go)'
      r'(?![\p{L}\p{N}])',
      unicode: true,
      caseSensitive: false,
    ).hasMatch(before);
  }

  /// Extends a place marker over up to two following words.
  static int _extendPlace(String text, int end) {
    var cursor = end;
    var words = 0;
    while (words < 2) {
      var i = cursor;
      while (i < text.length && _isSpace(text.codeUnitAt(i))) {
        i++;
      }
      final start = i;
      while (i < text.length && _isNameChar(text.codeUnitAt(i))) {
        i++;
      }
      if (i == start) break;
      final word = text.substring(start, i);
      if (word.length < 2) break;
      if (_placeStops.contains(word.toLowerCase())) break;
      cursor = i;
      words++;
    }
    return cursor;
  }

  static int _sentenceStart(String text, int position) {
    for (var i = position - 1; i >= 0; i--) {
      if (_isSentenceBreak(text.codeUnitAt(i))) return i + 1;
    }
    return 0;
  }

  static int _sentenceEnd(String text, int position) {
    for (var i = position; i < text.length; i++) {
      if (_isSentenceBreak(text.codeUnitAt(i))) return i;
    }
    return text.length;
  }

  static bool _isSentenceBreak(int unit) =>
      unit == 0x2E || // .
      unit == 0x21 || // !
      unit == 0x3F || // ?
      unit == 0x0A || // newline
      unit == 0x061F || // Arabic question mark ؟
      unit == 0x06D4; // Arabic full stop ۔

  static bool _isSpace(int unit) =>
      unit == 0x20 || unit == 0x09 || unit == 0x0A || unit == 0x0D;

  static bool _isNameChar(int unit) {
    if (unit >= 0x41 && unit <= 0x5A) return true; // A-Z
    if (unit >= 0x61 && unit <= 0x7A) return true; // a-z
    if (unit >= 0x0621 && unit <= 0x064A) return true; // Arabic letters
    if (unit >= 0x066E && unit <= 0x06D3) return true; // Arabic extensions
    if (unit == 0x27 || unit == 0x2D) return true; // ' and -
    return false;
  }

  static GuardTier _tierOf(List<Finding> findings) {
    var tier = GuardTier.t4;
    for (final finding in findings) {
      if (finding.code == 'SELF_HARM') continue;
      tier = tier.mostSevere(finding.tier);
    }
    return tier;
  }

  // ---------------------------------------------------------------------------
  // Regex construction
  // ---------------------------------------------------------------------------

  /// Arabic proclitics that can precede a word without changing its meaning
  /// for our purposes.
  static const List<String> _arabicPrefixes = <String>[
    '',
    'ال',
    'وال',
    'بال',
    'فال',
    'كال',
    'لل',
    'و',
    'ب',
    'ف',
    'ل',
  ];

  /// Matches an Arabic word with optional proclitics (`ال`, `و`, `ب`, `ل`, …).
  ///
  /// The proclitic is part of the match, so the masked span keeps the whole
  /// written word: "والسكري" becomes one token rather than a dangling "و".
  static RegExp _arabicAware(List<String> words) {
    final expanded = <String>{};
    for (final word in words) {
      for (final prefix in _arabicPrefixes) {
        expanded.add('$prefix$word');
      }
      // In a noun phrase the article appears on every noun, not only the
      // first: "الطبيب النفسي", "الحبوب المنع"? — the second form is covered
      // without needing a separate list entry.
      if (word.contains(' ')) {
        final parts = word.split(' ');
        for (final prefix in _arabicPrefixes) {
          expanded.add('$prefix${parts.join(' ال')}');
        }
      }
    }
    return _alternation(expanded, unicode: true);
  }

  static RegExp _plain(List<String> words, {bool arabicPrefixes = false}) {
    return _alternation(
      arabicPrefixes ? _withArabicPrefixes(words) : words,
      unicode: true,
    );
  }

  static Set<String> _withArabicPrefixes(List<String> words) {
    final expanded = <String>{};
    for (final word in words) {
      for (final prefix in _arabicPrefixes) {
        expanded.add('$prefix$word');
      }
    }
    return expanded;
  }

  /// Builds a word-bounded alternation, longest alternative first.
  static RegExp _alternation(Iterable<String> words, {required bool unicode}) {
    final sorted = words.toList()..sort((a, b) => b.length.compareTo(a.length));
    return RegExp(
      '(?<![\\p{L}\\p{N}])(${sorted.map(RegExp.escape).join('|')})'
      '(?![\\p{L}\\p{N}])',
      unicode: unicode,
      caseSensitive: false,
    );
  }

  /// Combines several regexes into one `a|b` pattern (each already bounded).
  static RegExp _combine(List<RegExp> patterns) {
    return RegExp(
      patterns.map((pattern) => '(?:${pattern.pattern})').join('|'),
      unicode: true,
      caseSensitive: false,
    );
  }

  static RegExp _buildKinship() {
    final arabic = _kinshipArabic.map(RegExp.escape).join('|');
    const english =
        r'my\s+(?:sister|brother|mother|father|wife|husband|son|daughter|'
        r'friend|aunt|uncle|grandmother|grandfather|girlfriend|boyfriend|'
        r'partner|cousin|boss|colleague|neighbou?r|teacher|doctor)';
    return RegExp(
      '(?<![\\p{L}\\p{N}])($arabic|$english)(?![\\p{L}\\p{N}])',
      unicode: true,
      caseSensitive: false,
    );
  }
}

/// Optional linguistic detector pack (A4/A6).
///
/// Formal shape/arithmetic checks are deliberately not locale packs: they run
/// in [EgressPipeline] regardless of this list.
abstract interface class LocalePack {
  /// Stable locale tag, for example `ar-DZ`.
  String get locale;

  /// Returns linguistic findings with offsets in [text].
  List<Finding> detect(String text);
}

/// The Algerian Arabic/Darija degraded-mode vocabulary (A6).
///
/// This pack is optional. It can supplement a model or provide reduced
/// rules-only coverage when no model is available. It is not a claim of full
/// dialect coverage; use the measurement corpus before changing thresholds
/// (A8/A36).
class ArDzLocalePack implements LocalePack {
  const ArDzLocalePack();

  @override
  String get locale => 'ar-DZ';

  @override
  List<Finding> detect(String text) => <Finding>[
    ...RulesOnlyClassifier._selfHarmFindings(text),
    ...RulesOnlyClassifier._healthFindings(text),
    ...RulesOnlyClassifier._persons(text),
    ...RulesOnlyClassifier._locations(text),
  ];
}

/// The ingress default: the deterministic sanitizers already ran, and no
/// content model is loaded. It never invents an unsafe verdict.
class RulesOnlyIngressClassifier implements IngressClassifier {
  const RulesOnlyIngressClassifier();

  @override
  Future<IngressClassification> classify(String text) async =>
      IngressClassification.safe;
}
