/// Pure, dependency-free guard logic: deterministic sensitive-data scanning
/// and the fail-closed parsing of the model's verdict.
///
/// This file is intentionally free of Flutter/platform imports so it can be
/// unit tested without initializing the on-device engines.
library;

import '../core/formal_checks.dart';

/// The final verdict for one transcript.
enum GuardVerdict { safe, blocked }

/// One category of sensitive data found in the transcript.
///
/// Only a masked hint of the matched text is kept: the raw value never needs
/// to be shown (or held) by the UI.
class SensitiveFinding {
  const SensitiveFinding({required this.label, required this.maskedSample});

  /// Human readable category, e.g. `Phone number`.
  final String label;

  /// Redacted excerpt, e.g. `+••••••`.
  final String maskedSample;
}

/// The outcome of a guard evaluation.
class ModelVerdict {
  const ModelVerdict({
    required this.verdict,
    required this.reason,
    required this.decidedBy,
    this.findings = const [],
    this.rawReply,
    this.redactedText,
    this.actionTaken,
    this.sentText,
  });

  final GuardVerdict verdict;
  final String reason;

  /// `rules` for the deterministic scanner, `model` for the on-device LLM and
  /// `model-error` when the model could not be run at all (fail closed).
  /// `model-uncertain` means it answered without reaching a verdict.
  final String decidedBy;

  final List<SensitiveFinding> findings;

  /// The model's raw reply, when the model produced one. Diagnostics only:
  /// it holds the verdict, never the transcript.
  final String? rawReply;

  /// The transcript with the values the rules found replaced by `X` runs, so
  /// the user can reuse the message without its secrets. Null when nothing was
  /// masked (a model-only block).
  final String? redactedText;

  /// Human-readable audit text for the demo UI.
  final String? actionTaken;

  /// The exact safe or masked text that reached the assistant, if any.
  final String? sentText;

  bool get isBlocked => verdict == GuardVerdict.blocked;

  /// True when the block happened because the classifier itself failed, not
  /// because of the message's content.
  bool get isModelError => decidedBy == 'model-error';
}

/// One detection and where it sits in the transcript.
///
/// Public because the policy layer needs the exact positions to pseudonymize
/// (replace a value with a token) instead of only redacting it. The scanner
/// itself is unchanged: this class used to be private.
class RuleSpan {
  const RuleSpan(this.label, this.start, this.end, {this.redact = true});

  /// Human readable category, e.g. `Phone number`.
  final String label;

  /// Offsets into the original (un-normalised) text.
  final int start;
  final int end;

  /// False for a keyword that names a category (`password`, `passport`): the
  /// word itself is not a secret, only the value after it is.
  final bool redact;
}

/// Deterministic detector for the sensitive data categories SYcore Guard
/// protects: phone numbers, emails, government IDs, payment cards, bank
/// accounts and credentials.
///
/// Rules run before the LLM and short-circuit it, so obvious leaks are caught
/// instantly and never depend on a 0.6B model's mood.
class SensitiveDataScanner {
  const SensitiveDataScanner();

  static final RegExp _email = RegExp(
    r'[A-Za-z0-9._%+-]+@[A-Za-z0-9-]+(?:\.[A-Za-z0-9-]+)+',
  );

  static final RegExp _cardCandidate = RegExp(
    r'(?<!\d)(?:\d[ -]?){12,18}\d(?!\d)',
  );

  // Uppercase on purpose: the optional space before each character must not
  // let the pattern consume the lowercase word after a valid IBAN
  // ("GB82…32 for the transfer"). A lowercase compact IBAN is handled by
  // [_ibanCompact].
  static final RegExp _iban = RegExp(
    r'\b[A-Z]{2}\d{2}(?:\s?[A-Z0-9]){10,30}\b',
  );

  /// A lowercase or mixed compact IBAN with no separators.
  static final RegExp _ibanCompact = RegExp(
    r'\b[a-zA-Z]{2}\d{2}[a-zA-Z0-9]{10,30}\b',
  );

  static final RegExp _ssn = RegExp(r'\b\d{3}-\d{2}-\d{4}\b');

  static final RegExp _phoneCandidate = RegExp(
    r'(?<!\d)(?:\+|00)?\(?\d[\d\s().-]{5,}\d(?!\d)',
  );

  static final RegExp _secretWords = RegExp(
    r'(password|passcode|pass\s?phrase|secret\s+(?:key|phrase|code)|'
    r'api[\s_-]?key|access[\s_-]?token|private[\s_-]?key|seed\s?phrase|'
    r'one[\s-]?time\s?(?:code|password)|'
    r'\botp\b|\bpin\b|كلمة\s+(?:المرور|السر)|الرمز\s+السري|'
    r'العبارة\s+السرية|مفتاح\s+سري|رمز\s+التحقق|'
    r'الباسورد|باسورد|باسوورد|mot\s+de\s+passe|mot\s+de\s+pass|'
    // French also names the value with "code secret" / "code confidentiel",
    // not only "mot de passe". "code" alone is too generic, so it needs the
    // qualifier to keep ticket/order codes out of the credential category.
    r"code\s+(?:secret|confidentiel|d['’]acc[eè]s))",
    caseSensitive: false,
    unicode: true,
  );

  static final RegExp _idWords = RegExp(
    r'(national\s?id|social\s?security|passport|identity\s?card|'
    r'رقم\s+(?:ال)?هوي(?:ة|تي|تك)|رقم\s+(?:البطاقة|الجواز)|جواز\s+السفر|'
    r'الهوية\s+الوطنية)',
    caseSensitive: false,
    unicode: true,
  );

  /// The value that follows a keyword: "password is hunter2", "هي 1234",
  /// "passport number is A1234567". Only an explicit `is`/`=`/`:` (or the
  /// Arabic `هي`/`هو`) makes the next token a value, so "I forgot my password
  /// yesterday" hides nothing.
  static final RegExp _valueAfterKeyword = RegExp(
    r'^\s*(?:(?:number|no\.?|code|رقم|الرقم)\s+)?'
    // The Darija possessive sits between the keyword and the verb
    // ("كلمة السر تاعي هي …"); it belongs to the keyword phrase, not the value.
    r'(?:(?:تاعي|تاعك|تاعو|ديالي|ديالك)\s*)?'
    r'(?:is|are|was|were|est|sont|هي|هو|=|:)\s*([^\s,;:]+)',
    caseSensitive: false,
    unicode: true,
  );

  static final RegExp _asciiDigit = RegExp(r'[0-9]');

  static final RegExp _trailingPunctuation = RegExp(r'[.,;:!?]+$');

  /// Credentials keep a trailing `!`: users routinely put it inside the
  /// password (`demoSecret482!`), and it is not a sentence boundary in the
  /// middle of a value. Sentences still lose `.`, `,`, `;`, `:` and `?`.
  static final RegExp _credentialTrailingPunctuation = RegExp(r'[.,;:?]+$');

  /// The first digit run close to an ID keyword, used when the sentence names
  /// the document and appends the number without an `is`/`هي` separator
  /// ("رقم الهوية التجريبي 123456789").
  static final RegExp _idValueAfterKeyword = RegExp(
    r'[^.,;:!?\n]{0,40}?(\d{6,})',
  );

  /// Arabic-Indic and Persian digits, which `\d` does not match.
  static final RegExp _nonAsciiDigit = RegExp('[٠-٩۰-۹]');

  /// Scans [text] and returns one finding per matched category.
  List<SensitiveFinding> scan(String text) {
    if (text.trim().isEmpty) return const [];

    final findings = <SensitiveFinding>[];
    final seenLabels = <String>{};

    for (final found in detectSpans(text)) {
      if (!seenLabels.add(found.label)) continue;
      findings.add(
        SensitiveFinding(
          label: found.label,
          maskedSample: mask(text.substring(found.start, found.end)),
        ),
      );
    }

    return findings;
  }

  /// [text] with every detected value replaced by a run of `X`s.
  ///
  /// The length is kept, so the reader sees how much was hidden without
  /// learning the value; format characters inside a value are hidden too.
  /// Category keywords ("password", "passport") stay readable: they say what
  /// was found, not what the secret is.
  String redact(String text) {
    if (text.trim().isEmpty) return text;

    final spans = detectSpans(text).where((found) => found.redact).toList()
      ..sort((a, b) => a.start.compareTo(b.start));
    if (spans.isEmpty) return text;

    final buffer = StringBuffer();
    var cursor = 0;
    for (final span in spans) {
      // Two rules can match the same value (a card is also a long number).
      if (span.start < cursor) continue;
      buffer.write(text.substring(cursor, span.start));
      buffer.write('X' * (span.end - span.start));
      cursor = span.end;
    }
    buffer.write(text.substring(cursor));
    return buffer.toString();
  }

  /// All matches, with their positions, so [scan] can show a sample,
  /// [redact] can replace the value itself, and the policy layer can
  /// pseudonymize it.
  ///
  /// Matching runs on [text] with Arabic-Indic digits normalised to ASCII; the
  /// normalisation is one character for one character, so every span still
  /// points at the original text.
  List<RuleSpan> detectSpans(String text) {
    final normalized = _normalizeDigits(text);
    final found = <RuleSpan>[];

    for (final match in _email.allMatches(normalized)) {
      found.add(RuleSpan('Email address', match.start, match.end));
    }

    // Payment cards are only reported when the checksum validates, which keeps
    // long order numbers from being mistaken for cards.
    for (final match in _cardCandidate.allMatches(normalized)) {
      if (luhnValid(_digitsOnly(match.group(0)!))) {
        found.add(RuleSpan('Payment card number', match.start, match.end));
      }
    }

    for (final match in _iban.allMatches(normalized)) {
      if (ibanValid(match.group(0)!)) {
        found.add(RuleSpan('Bank account (IBAN)', match.start, match.end));
      }
    }

    for (final match in _ibanCompact.allMatches(normalized)) {
      final raw = match.group(0)!;
      // The uppercase compact form is already covered by [_iban].
      if (raw == raw.toUpperCase()) continue;
      if (ibanValid(raw)) {
        found.add(RuleSpan('Bank account (IBAN)', match.start, match.end));
      }
    }

    for (final match in _ssn.allMatches(normalized)) {
      found.add(RuleSpan('Government ID number', match.start, match.end));
    }

    for (final match in _phoneCandidate.allMatches(normalized)) {
      if (_looksLikePhone(match.group(0)!)) {
        found.add(RuleSpan('Phone number', match.start, match.end));
      }
    }

    for (final match in _secretWords.allMatches(normalized)) {
      found.add(
        RuleSpan('Credential or secret', match.start, match.end, redact: false),
      );
      final value = _valueSpan(normalized, match.end, keepBang: true);
      if (value != null) {
        found.add(RuleSpan('Credential or secret', value.$1, value.$2));
      }
    }

    for (final idMatch in _idWords.allMatches(normalized)) {
      final value =
          _valueSpan(normalized, idMatch.end, requireDigit: true) ??
          _idDigitsAfter(normalized, idMatch.end);
      final label = value == null
          ? 'Government ID reference'
          : 'Government ID number';
      found.add(RuleSpan(label, idMatch.start, idMatch.end, redact: false));
      if (value != null) {
        found.add(RuleSpan(label, value.$1, value.$2));
      }
    }

    return _dropOverlaps(found);
  }

  /// Priority used to remove a weaker span that sits inside a stronger one.
  ///
  /// A phone-shaped digit run inside an IBAN, a card, an SSN, an e-mail or a
  /// credential is evidence of the outer value, not a phone number of its own.
  static const Map<String, int> _spanPriority = <String, int>{
    'Bank account (IBAN)': 5,
    'Payment card number': 5,
    'Government ID number': 4,
    'Government ID reference': 4,
    'Email address': 3,
    'Credential or secret': 3,
    'Phone number': 1,
  };

  static int _priorityOf(RuleSpan span) => _spanPriority[span.label] ?? 0;

  /// Drops every span that another, stronger span fully contains.
  static List<RuleSpan> _dropOverlaps(List<RuleSpan> spans) {
    final kept = <RuleSpan>[];
    final seen = <String>{};
    for (final span in spans) {
      if (!seen.add('${span.label}\u0000${span.start}\u0000${span.end}')) {
        continue;
      }
      final containedByStronger = spans.any((other) {
        if (identical(other, span)) return false;
        final contains = other.start <= span.start && other.end >= span.end;
        if (!contains) return false;
        if (_priorityOf(other) > _priorityOf(span)) return true;
        // Same priority: keep the wider span, which carries the same evidence.
        return _priorityOf(other) == _priorityOf(span) &&
            (other.end - other.start) > (span.end - span.start);
      });
      if (!containedByStronger) kept.add(span);
    }
    return kept;
  }

  /// The span of the secret after a keyword, or null when the text names a
  /// category without giving a value.
  static (int, int)? _valueSpan(
    String text,
    int keywordEnd, {
    bool requireDigit = false,
    bool keepBang = false,
  }) {
    final match = _valueAfterKeyword.firstMatch(text.substring(keywordEnd));
    if (match == null) return null;
    final raw = match.group(1)!;
    final value = raw.replaceFirst(
      keepBang ? _credentialTrailingPunctuation : _trailingPunctuation,
      '',
    );
    if (value.isEmpty) return null;
    if (requireDigit && !_asciiDigit.hasMatch(value)) return null;
    // The token is the last thing the pattern matches, so it ends with the
    // whole match; the value may lose trailing sentence punctuation.
    final end = keywordEnd + match.end;
    return (end - raw.length, end - raw.length + value.length);
  }

  /// A digit run that follows an ID keyword without an `is`/`هي` separator.
  ///
  /// Only searches the same clause and the next 40 characters, so a date in a
  /// later sentence is never read as an identity number.
  static (int, int)? _idDigitsAfter(String text, int keywordEnd) {
    final match = _idValueAfterKeyword.firstMatch(text.substring(keywordEnd));
    if (match == null) return null;
    final digits = match.group(1)!;
    final groupEnd = keywordEnd + match.end;
    return (groupEnd - digits.length, groupEnd);
  }

  /// Maps ٠-٩ (U+0660–U+0669) and ۰-۹ (U+06F0–U+06F9) to ASCII digits.
  ///
  /// Arabic-speaking users often type numbers this way, and `\d` does not match
  /// them. Each digit maps to exactly one character, so spans stay valid.
  static String _normalizeDigits(String text) {
    if (!_nonAsciiDigit.hasMatch(text)) return text;
    final buffer = StringBuffer();
    for (final rune in text.runes) {
      if (rune >= 0x0660 && rune <= 0x0669) {
        buffer.writeCharCode(rune - 0x0660 + 0x30);
      } else if (rune >= 0x06F0 && rune <= 0x06F9) {
        buffer.writeCharCode(rune - 0x06F0 + 0x30);
      } else {
        buffer.writeCharCode(rune);
      }
    }
    return buffer.toString();
  }

  /// Leaves only the first character visible so a finding can be shown in the
  /// UI without echoing the secret back to the user (or to logs).
  static String mask(String value) {
    final trimmed = value.trim();
    if (trimmed.isEmpty) return '';
    if (trimmed.length <= 2) return '••';
    final hidden = (trimmed.length - 1).clamp(1, 8);
    return '${trimmed[0]}${'•' * hidden}';
  }

  static String _digitsOnly(String value) =>
      value.replaceAll(RegExp(r'[^0-9]'), '');

  /// Distinguishes a phone number from a run of unrelated numbers.
  ///
  /// A bare list such as `100 200 300` or `2024 2025 2026` is not a phone
  /// number: spaces are only accepted in international (`+33 1 23 45 67 89`)
  /// or parenthesised (`(415) 555-0132`) formats. Separated numbers also need
  /// at least nine digits, which rejects year ranges like `2024-2025`.
  static bool _looksLikePhone(String candidate) {
    final digits = _digitsOnly(candidate);
    if (digits.length < 8 || digits.length > 15) return false;

    final trimmed = candidate.trimLeft();
    final international = trimmed.startsWith('+') || trimmed.startsWith('00');
    final parenthesised = candidate.contains('(') || candidate.contains(')');
    final hasSpace = RegExp(r'\s').hasMatch(candidate);
    final hasSeparator = RegExp(r'[.\-]').hasMatch(candidate);

    if (hasSpace &&
        !international &&
        !parenthesised &&
        !digits.startsWith('0')) {
      return false;
    }
    // A bare 14-digit run is an IBAN tail or an order/reference number, not a
    // phone. Real phone numbers without separators stay at 12 digits or fewer.
    if (!hasSpace &&
        !hasSeparator &&
        !parenthesised &&
        !international &&
        digits.length > 12) {
      return false;
    }
    if ((hasSpace || hasSeparator) && digits.length < 9) return false;

    if (hasSpace || hasSeparator || parenthesised) {
      final groups = candidate
          .split(RegExp(r'[^0-9]+'))
          .where((group) => group.isNotEmpty);
      if (groups.any((group) => group.length > 5)) return false;
    }

    return true;
  }
}

/// Applies the deterministic rules to one transcript.
class GuardRules {
  const GuardRules([this._scanner = const SensitiveDataScanner()]);

  final SensitiveDataScanner _scanner;

  ModelVerdict evaluate(String transcript) {
    final findings = _scanner.scan(transcript);
    if (findings.isEmpty) {
      return const ModelVerdict(
        verdict: GuardVerdict.safe,
        reason: 'No sensitive pattern was detected by the on-device rules.',
        decidedBy: 'rules',
      );
    }
    final redacted = _scanner.redact(transcript);
    return ModelVerdict(
      verdict: GuardVerdict.blocked,
      reason: 'Sensitive data detected before the request left the device.',
      decidedBy: 'rules',
      findings: findings,
      redactedText: redacted == transcript ? null : redacted,
    );
  }
}

/// Maps the LLM's raw reply to a verdict — **fail closed**.
///
/// A small instruct model rarely answers with one bare word: it may think
/// first, write "The transcript is SAFE.", or explain "The text does not
/// contain personal data". The parser therefore accepts either a decisive
/// keyword or a clear sentence about personal data instead of demanding an
/// exact reply, and still blocks anything that decides nothing (empty output,
/// a refusal, a tool call, an exception).
///
/// A reply that both blocks and clears is blocked: `BLOCKED`, `UNSAFE` and a
/// positive statement always win over `SAFE` and a negated one.
class GuardVerdictParser {
  const GuardVerdictParser._();

  static final RegExp _thinkBlock = RegExp(
    r'<think>[\s\S]*?</think>',
    caseSensitive: false,
  );

  static final RegExp _channelBlock = RegExp(
    r'<\|channel>[\s\S]*?<channel\|>',
    caseSensitive: false,
  );

  /// `SENSITIVE` is deliberately absent: it appears in innocent replies such
  /// as "the text does not contain sensitive data" and used to block them.
  static final RegExp _blockedWord = RegExp(
    r'\bBLOCKED\b|\bNOT\s+SAFE\b|\bUNSAFE\b|'
    r'^\s*(?:PERSON_NAMED|PERSON_GENERIC|LOCATION|HEALTH)\s*:',
    caseSensitive: false,
    multiLine: true,
  );

  static final RegExp _safeWord = RegExp(r'\bSAFE\b');

  /// The sentence a model writes when it reasons instead of answering with a
  /// keyword, e.g. "The text does not contain personal data" or "It contains
  /// personal data (card number)". Bare category words are not matched: the
  /// categories are usually listed right after a negated phrase
  /// ("does not contain personal data (phone, email, ID)").
  static final RegExp _sensitivePhrase = RegExp(
    r'\b(?:personal|sensitive|private)\s+(?:data|information|details)\b'
    r'|\bis\s+sensitive\b|\bare\s+sensitive\b'
    r'|\bcontains?\s+(?:a|an|any)\s+'
    r'(?:phone|e-?mail|card|password|passport|bank|iban|address)\b',
    caseSensitive: false,
  );

  static final RegExp _negation = RegExp(
    r"\bnot\b|\bno\b|\bnever\b|\bwithout\b|\bnone\b|\bdoesn'?t\b|"
    r"\bdon'?t\b|\bisn'?t\b|\bfree\s+of\b|\bzero\b",
    caseSensitive: false,
  );

  /// How far before a sensitive phrase a negation still applies ("does not
  /// contain any sensitive personal data" has four words in between).
  static const int _negationWindow = 28;

  /// Drops reasoning so a thinking model's scratchpad is never read as its
  /// answer. An unterminated block (a reply cut off by the token cap) is
  /// dropped as well.
  static String stripReasoning(String rawReply) {
    var text = rawReply
        .replaceAll(_thinkBlock, ' ')
        .replaceAll(_channelBlock, ' ');
    final open = text.toLowerCase().indexOf('<think>');
    if (open >= 0) text = text.substring(0, open);
    return text;
  }

  /// True when [rawReply] already contains a decisive word.
  static bool hasVerdict(String rawReply) => verdictIn(rawReply) != null;

  /// The decisive verdict in [rawReply], or null when it decides nothing.
  ///
  /// Blocking evidence wins: a reply that mentions both a block and a clear
  /// verdict is blocked.
  static GuardVerdict? verdictIn(String rawReply) {
    final text = stripReasoning(rawReply);
    final upper = text.toUpperCase();
    if (_blockedWord.hasMatch(upper)) return GuardVerdict.blocked;

    final phrased = _phrasedVerdict(text.toLowerCase());
    if (phrased == GuardVerdict.blocked) return GuardVerdict.blocked;
    if (_safeWord.hasMatch(upper)) return GuardVerdict.safe;
    return phrased;
  }

  /// Reads "contains personal data" / "does not contain personal data".
  ///
  /// Every mention is judged by the words just before it, so a sentence that
  /// both states a leak and clears another category ("contains personal data
  /// (card number) and does not contain email") still blocks.
  static GuardVerdict? _phrasedVerdict(String text) {
    var positive = false;
    var negative = false;

    for (final match in _sensitivePhrase.allMatches(text)) {
      final start = match.start - _negationWindow;
      final before = text.substring(start < 0 ? 0 : start, match.start);
      if (_negation.hasMatch(before)) {
        negative = true;
      } else {
        positive = true;
      }
    }

    if (positive) return GuardVerdict.blocked;
    if (negative) return GuardVerdict.safe;
    return null;
  }

  /// Never returns null: a reply with no decisive word blocks.
  static GuardVerdict parse(String rawReply) =>
      verdictIn(rawReply) ?? GuardVerdict.blocked;
}
