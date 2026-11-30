import '../core/types.dart';

/// The result of reversible pseudonymization.
class MaskingResult {
  const MaskingResult({required this.text, required this.maskingMap});

  /// The text to send, with tokens such as `[PERSON_1]`.
  final String text;

  /// The token → original-value dictionary. Handed to the host, never stored
  /// by the guard (D17/D24).
  final MaskingMap maskingMap;
}

/// Replaces sensitive values with reversible tokens, and puts them back.
///
/// Token shape is `[PERSON_1]`, `[LOCATION_1]`, `[HEALTH_1]`, …: short enough
/// for a small model, stable across a conversation, and readable by a human
/// reviewing the "this will be sent" screen (D12).
///
/// Token stability across a conversation (A32): pass the previous
/// [MaskingMap] as [previous] so counters continue where they left off and the
/// same value always gets the same token. Without [previous], counters start
/// at 1 for this call only.
///
/// Two protections are built in:
///
/// 1. **Token injection.** A user (or a document quoted in the prompt) can
///    contain a literal `[PERSON_1]`. If the model echoed it, the host could
///    rehydrate a value the user never wrote. [sanitizeTokenInjection] escapes
///    any token-like sequence before the text is sent, so only tokens the
///    guard itself generated can survive.
/// 2. **Overlap.** Two rules can match the same value (a card is also a long
///    number). Overlapping spans are merged before tokens are assigned, so a
///    value is never replaced twice.
class Pseudonymizer {
  const Pseudonymizer();

  /// Matches a literal token a user might type: `[PERSON_1]`, `[person_12]`.
  static final RegExp _tokenLike = RegExp(
    r'\[\s*[A-Za-z][A-Za-z0-9_]{0,31}\s*_\s*\d{1,6}\s*\]',
  );

  /// Matches chat-template special tokens such as `<|im_start|>`.
  static final RegExp _chatSpecial = RegExp(r'<\|[^|]{0,40}\|>');

  /// Escapes sequences that could be mistaken for a guard token.
  ///
  /// The replacement is one UTF-16 code unit for one, so every span computed
  /// on the original text stays valid on the escaped text.
  static String sanitizeTokenInjection(String text) {
    if (text.isEmpty) return text;
    var out = text.replaceAllMapped(
      _tokenLike,
      (match) => _escapeBrackets(match.group(0)!),
    );
    out = out.replaceAllMapped(
      _chatSpecial,
      (match) => _escapeAngles(match.group(0)!),
    );
    out = out.replaceAll('⟦', '［').replaceAll('⟧', '］');
    return out;
  }

  /// Replaces every redactable [findings] span in [text] with a token.
  ///
  /// If [previous] is supplied (the [MaskingMap] from an earlier check in the
  /// same conversation), existing token→value mappings are reused and counters
  /// continue from where they left off, so the same value always receives the
  /// same token across turns (A32).
  MaskingResult pseudonymize(
    String text,
    List<Finding> findings, {
    MaskingMap? previous,
  }) {
    if (text.isEmpty) {
      return const MaskingResult(text: '', maskingMap: MaskingMap.empty());
    }

    // Escaping is idempotent and one-for-one, so spans computed on [text] are
    // still valid on the escaped copy.
    final escaped = sanitizeTokenInjection(text);
    final spans = _merge(escaped, findings);
    if (spans.isEmpty) {
      return MaskingResult(text: escaped, maskingMap: const MaskingMap.empty());
    }

    final entries = <String, String>{};
    if (previous != null) {
      entries.addAll(previous.entries);
    }
    final tokenByValue = <String, String>{};
    // Rebuild the reverse map: value → token, so repeated values reuse tokens.
    for (final entry in entries.entries) {
      tokenByValue[entry.value] = entry.key;
    }
    final counters = <String, int>{};
    // Initialise counters from existing entries so numbering continues.
    for (final token in entries.keys) {
      final code = _tokenCodeFromToken(token);
      final index = _indexFromToken(token);
      final current = counters[code] ?? 0;
      if (index > current) counters[code] = index;
    }
    final buffer = StringBuffer();
    var cursor = 0;

    for (final span in spans) {
      buffer.write(escaped.substring(cursor, span.start));
      final value = escaped.substring(span.start, span.end);
      final token = tokenByValue.putIfAbsent(value, () {
        final code = _tokenCode(span.code);
        final index = (counters[code] ?? 0) + 1;
        counters[code] = index;
        final generated = '[${code}_$index]';
        entries[generated] = value;
        return generated;
      });
      buffer.write(token);
      cursor = span.end;
    }
    buffer.write(escaped.substring(cursor));

    return MaskingResult(
      text: buffer.toString(),
      maskingMap: MaskingMap.of(entries),
    );
  }

  /// Puts the original values back into a model reply.
  ///
  /// Only exact tokens present in [map] are replaced. A token the user typed
  /// was escaped before sending, so it cannot be rehydrated by accident.
  String rehydrate(String text, MaskingMap map) {
    if (text.isEmpty || map.isEmpty) return text;
    final tokens = map.entries.keys.toList()
      ..sort((a, b) => b.length.compareTo(a.length));
    var out = text;
    for (final token in tokens) {
      final value = map[token];
      if (value != null && value.isNotEmpty) {
        out = out.replaceAll(token, value);
      }
    }
    return out;
  }

  /// The token prefix for a finding code.
  static String _tokenCode(String findingCode) {
    if (findingCode.startsWith('PERSON')) return 'PERSON';
    return switch (findingCode) {
      'LOCATION' => 'LOCATION',
      'HEALTH' => 'HEALTH',
      'CONTACT' => 'CONTACT',
      'DATE_OF_BIRTH' => 'DOB',
      'IP_ADDRESS' => 'IP',
      'ORG' => 'ORG',
      _ => 'SENSITIVE',
    };
  }

  /// Extracts the code prefix from a token like `[PERSON_1]`.
  static String _tokenCodeFromToken(String token) {
    final inner = token.substring(1, token.length - 1); // strip [ ]
    final underscore = inner.indexOf('_');
    if (underscore < 0) return 'SENSITIVE';
    return inner.substring(0, underscore);
  }

  /// Extracts the index from a token like `[PERSON_1]`.
  static int _indexFromToken(String token) {
    final inner = token.substring(1, token.length - 1);
    final underscore = inner.lastIndexOf('_');
    if (underscore < 0) return 0;
    final suffix = inner.substring(underscore + 1);
    return int.tryParse(suffix) ?? 0;
  }

  /// Sorts and merges overlapping spans. The most severe code wins.
  static List<_MergedSpan> _merge(String text, List<Finding> findings) {
    final sorted =
        findings
            .where(
              (finding) =>
                  finding.redact &&
                  finding.start >= 0 &&
                  finding.end <= text.length &&
                  finding.start < finding.end,
            )
            .toList()
          ..sort((a, b) {
            final byStart = a.start.compareTo(b.start);
            return byStart != 0 ? byStart : b.end.compareTo(a.end);
          });

    final merged = <_MergedSpan>[];
    for (final finding in sorted) {
      if (merged.isNotEmpty && finding.start < merged.last.end) {
        final last = merged.last;
        if (finding.end > last.end) last.end = finding.end;
        if (finding.tier.rank < last.tier.rank) {
          last.code = finding.code;
          last.tier = finding.tier;
        }
      } else {
        merged.add(
          _MergedSpan(
            code: finding.code,
            start: finding.start,
            end: finding.end,
            tier: finding.tier,
          ),
        );
      }
    }
    return merged;
  }

  static String _escapeBrackets(String value) =>
      value.replaceAll('[', '［').replaceAll(']', '］');

  static String _escapeAngles(String value) =>
      value.replaceAll('<', '＜').replaceAll('>', '＞');
}

class _MergedSpan {
  _MergedSpan({
    required this.code,
    required this.start,
    required this.end,
    required this.tier,
  });

  String code;
  int start;
  int end;
  GuardTier tier;
}
