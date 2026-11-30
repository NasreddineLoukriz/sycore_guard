/// Grounding for model output (A41).
///
/// A JSON Schema guarantees the *shape* of a reply, never its *connection* to
/// the input: a model can return a perfectly valid object quoting text that is
/// not in the message. [QuoteVerifier] is the mandatory gate between the model
/// and the arbiter:
///
/// * every `quote` must exist in the text;
/// * the offsets are computed **from the text**, never taken from the model;
/// * a quote that cannot be found is dropped;
/// * when too many quotes are dropped the model is untrustworthy and the
///   caller must fail closed.
///
/// Matching is forgiving in two ways that do not weaken grounding:
///
/// * Arabic-Indic and Extended Arabic-Indic digits compare equal to ASCII
///   digits (`٠٦٦٣` matches `0663`), because a model may normalise numbers;
/// * runs of whitespace compare equal to a single space, because a model may
///   collapse a line break.
///
/// Both normalisations are one-to-one enough to map a match back to the exact
/// original offsets, so the text that is masked is always the text the author
/// wrote.
library;

/// One quote as returned by the model, before grounding.
class RawQuote {
  const RawQuote({
    required this.quote,
    required this.category,
    this.confidence = 1.0,
  });

  /// The verbatim text the model claims it found.
  final String quote;

  /// A schema category such as `PERSON_NAME` or `PHONE`.
  final String category;

  /// The model's own 0..1 confidence.
  final double confidence;
}

/// A quote that was found in the source text, with source offsets.
class VerifiedQuote {
  const VerifiedQuote({
    required this.quote,
    required this.category,
    required this.confidence,
    required this.start,
    required this.end,
  });

  final String quote;
  final String category;
  final double confidence;

  /// Offsets into the **original** text.
  final int start;
  final int end;

  int get length => end - start;
}

/// The result of [QuoteVerifier.verify].
class QuoteVerification {
  const QuoteVerification({
    required this.verified,
    required this.total,
    required this.dropped,
    required this.maxDropRatio,
  });

  /// Grounded quotes, in text order.
  final List<VerifiedQuote> verified;

  /// Unique quotes the model returned.
  final int total;

  /// Quotes that could not be located (including malformed ones).
  final int dropped;

  /// The threshold this verification was evaluated with.
  final double maxDropRatio;

  /// True when the model is too unreliable to trust: at least one quote was
  /// dropped and the drop ratio is above [maxDropRatio].
  ///
  /// A reply with zero findings is not untrustworthy: silence is a valid
  /// answer (A18).
  bool get isUntrustworthy =>
      total > 0 && dropped > 0 && dropped / total > maxDropRatio;
}

/// Grounds model quotes in the text (A41).
class QuoteVerifier {
  const QuoteVerifier({this.maxDropRatio = 0.2});

  /// Above this fraction of ungrounded quotes the reply is treated as
  /// unreliable and the caller fails closed. The open question in the decision
  /// log suggests 20%; it is configurable per call site.
  final double maxDropRatio;

  /// Duplicate `(quote, category)` pairs are collapsed so a model repeating
  /// itself does not lower the drop ratio. A grounded quote masks **every**
  /// occurrence in the text, not just one; otherwise a repeated name/number
  /// could leave an identical unmasked copy behind. Occurrences are located
  /// from the end first (A34), then returned in source order.
  QuoteVerification verify(String text, Iterable<RawQuote> quotes) {
    final unique = <String, RawQuote>{};
    for (final quote in quotes) {
      final key = '${quote.category}\u0000${quote.quote}';
      unique.putIfAbsent(key, () => quote);
    }
    if (unique.isEmpty) {
      return QuoteVerification(
        verified: const <VerifiedQuote>[],
        total: 0,
        dropped: 0,
        maxDropRatio: maxDropRatio,
      );
    }

    final haystack = _normalize(text);
    final verified = <VerifiedQuote>[];
    var dropped = 0;

    for (final raw in unique.values) {
      final needle = _normalize(raw.quote).text.trim();
      if (needle.isEmpty) {
        dropped++;
        continue;
      }

      final matches = _findAll(haystack.text, needle);
      if (matches.isEmpty) {
        dropped++;
        continue;
      }

      var validMatch = false;
      for (final match in matches) {
        final start = haystack.originalIndex[match];
        final end = haystack.originalIndex[match + needle.length - 1] + 1;
        if (start < 0 || end <= start || end > text.length) continue;
        validMatch = true;
        verified.add(
          VerifiedQuote(
            quote: text.substring(start, end),
            category: raw.category,
            confidence: raw.confidence.clamp(0.0, 1.0),
            start: start,
            end: end,
          ),
        );
      }
      if (!validMatch) dropped++;
    }

    verified.sort((a, b) => a.start.compareTo(b.start));
    return QuoteVerification(
      verified: List<VerifiedQuote>.unmodifiable(verified),
      total: unique.length,
      dropped: dropped,
      maxDropRatio: maxDropRatio,
    );
  }

  /// Finds every occurrence of [needle] in [haystack], scanning from the end
  /// first so the last occurrence retains A34's preference.
  static List<int> _findAll(String haystack, String needle) {
    final matches = <int>[];
    var limit = haystack.length - 1;
    while (limit >= 0) {
      final index = haystack.lastIndexOf(needle, limit);
      if (index < 0) break;
      matches.add(index);
      limit = index - 1;
    }
    return matches;
  }

  /// Normalises digits and whitespace, keeping a map from every normalised
  /// code unit back to its original offset.
  static _Normalized _normalize(String input) {
    final buffer = StringBuffer();
    final originalIndex = <int>[];
    var index = 0;
    while (index < input.length) {
      final unit = input.codeUnitAt(index);
      if (_isWhitespace(unit)) {
        buffer.write(' ');
        originalIndex.add(index);
        index++;
        while (index < input.length && _isWhitespace(input.codeUnitAt(index))) {
          index++;
        }
        continue;
      }
      final digit = _asciiDigit(unit);
      if (digit != null) {
        buffer.writeCharCode(0x30 + digit);
      } else {
        buffer.write(input[index]);
      }
      originalIndex.add(index);
      index++;
    }
    return _Normalized(buffer.toString(), originalIndex);
  }

  static int? _asciiDigit(int unit) {
    if (unit >= 0x30 && unit <= 0x39) return unit - 0x30; // 0-9
    if (unit >= 0x0660 && unit <= 0x0669) return unit - 0x0660; // ٠-٩
    if (unit >= 0x06F0 && unit <= 0x06F9) return unit - 0x06F0; // ۰-۹
    return null;
  }

  static bool _isWhitespace(int unit) =>
      unit == 0x20 || // space
      unit == 0x09 || // tab
      unit == 0x0A || // LF
      unit == 0x0D || // CR
      unit == 0x00A0 || // NBSP
      unit == 0x2000 ||
      unit == 0x2001 ||
      unit == 0x2002 ||
      unit == 0x2003 ||
      unit == 0x2009 ||
      unit == 0x202F ||
      unit == 0x3000;
}

class _Normalized {
  const _Normalized(this.text, this.originalIndex);

  final String text;
  final List<int> originalIndex;
}
