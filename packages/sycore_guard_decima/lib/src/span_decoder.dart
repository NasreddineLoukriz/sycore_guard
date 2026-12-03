/// Pure span decoding for the Decima PII model.
///
/// Nothing here touches ONNX, FFI or Flutter: the model emits one BIO tag per
/// token, and this file turns those tags plus the token offsets into spans.
/// Keeping it dependency-free lets the parity suite run on any machine.
library;

import 'dart:math' as math;

/// A model span, in UTF-16 offsets into the original text.
class ModelSpan {
  const ModelSpan({
    required this.start,
    required this.end,
    required this.label,
    required this.text,
  });

  /// Inclusive UTF-16 start.
  final int start;

  /// Exclusive UTF-16 end.
  final int end;

  /// The model label without its BIO prefix, e.g. `PERSON_NAME`.
  final String label;

  /// `text.substring(start, end)`.
  final String text;

  @override
  bool operator ==(Object other) =>
      other is ModelSpan &&
      other.start == start &&
      other.end == end &&
      other.label == label;

  @override
  int get hashCode => Object.hash(start, end, label);

  @override
  String toString() => 'ModelSpan($label, $start..$end, "$text")';
}

/// The window geometry the model was trained and evaluated with.
///
/// `maxWindow` includes the `[CLS]`/`[SEP]` pair, so the body is
/// `maxWindow - 2` tokens. `stride` is the step between overlapping windows.
class WindowPlan {
  const WindowPlan({this.maxWindow = 256, this.stride = 192});

  final int maxWindow;
  final int stride;

  int get bodyLength => maxWindow - 2;

  /// The body start of every window needed for [tokenCount] tokens.
  ///
  /// The last window is clamped to end at the last token, so the tail is never
  /// dropped. A short input needs a single window starting at 0.
  List<int> starts(int tokenCount) {
    if (tokenCount <= bodyLength) return const <int>[0];
    final starts = <int>[];
    for (var start = 0; start < tokenCount - bodyLength; start += stride) {
      starts.add(start);
    }
    starts.add(tokenCount - bodyLength);
    return starts;
  }
}

/// Maps every UTF-8 byte boundary of [text] to a UTF-16 index.
///
/// The tokenizer reports **byte** offsets; Dart strings are UTF-16. The map has
/// `utf8.encode(text).length + 1` entries and `-1` at byte positions that fall
/// inside a multi-byte character, so a bad offset is caught instead of silently
/// slicing the wrong character.
List<int> byteToUtf16Map(String text) {
  final bytes = _utf8Length(text);
  final map = List<int>.filled(bytes + 1, -1);
  var byteIndex = 0;
  var utf16Index = 0;
  map[0] = 0;
  for (final rune in text.runes) {
    byteIndex += _runeByteLength(rune);
    utf16Index += rune > 0xFFFF ? 2 : 1;
    map[byteIndex] = utf16Index;
  }
  return map;
}

/// Translates a tokenizer byte offset to a UTF-16 index.
///
/// Throws [StateError] when [byteOffset] is not a character boundary.
int utf16AtByte(List<int> map, int byteOffset) {
  if (byteOffset < 0 || byteOffset >= map.length || map[byteOffset] < 0) {
    throw StateError(
      'Tokenizer offset $byteOffset is not a UTF-8 character boundary',
    );
  }
  return map[byteOffset];
}

/// Decodes BIO tags into trimmed, filtered [ModelSpan]s.
///
/// [offsets] and [tokenLabels] are parallel. Offsets are UTF-16. An offset pair
/// with `start == end` is a special token and is skipped.
List<ModelSpan> decodeSpans({
  required String text,
  required List<List<int>> offsets,
  required List<String> tokenLabels,
}) {
  final spans = <_RawSpan>[];
  _RawSpan? current;
  for (var i = 0; i < math.min(offsets.length, tokenLabels.length); i++) {
    final start = offsets[i][0];
    final end = offsets[i][1];
    final tag = tokenLabels[i];
    if (start == end) continue;
    if (tag == 'O') {
      if (current != null && text.substring(start, end).trim().isEmpty) {
        continue;
      }
      if (current != null) spans.add(current);
      current = null;
      continue;
    }
    final separator = tag.indexOf('-');
    if (separator <= 0) continue;
    final bio = tag.substring(0, separator);
    final type = tag.substring(separator + 1);
    if (current != null && bio == 'I' && current.label == type) {
      current.end = end;
    } else {
      if (current != null) spans.add(current);
      current = _RawSpan(start: start, end: end, label: type);
    }
  }
  if (current != null) spans.add(current);

  final result = <ModelSpan>[];
  for (final span in spans) {
    final label = span.label;
    var start = span.start;
    var end = span.end;
    while (start < end && _isTrimLeft(text.substring(start, start + 1))) {
      start++;
    }
    while (end > start && _isTrimRight(text, start, end, label)) {
      end--;
    }
    if (start >= end) continue;
    final value = text.substring(start, end);
    const minDigits = <String, int>{
      'PHONE': 6,
      'CARD': 12,
      'IBAN': 10,
      'NATIONAL_ID': 5,
      'PASSPORT': 5,
      'DATE_OF_BIRTH': 2,
      'IP_ADDRESS': 4,
    };
    if (minDigits.containsKey(label) &&
        RegExp(r'[0-9٠-٩۰-۹]').allMatches(value).length < minDigits[label]!) {
      continue;
    }
    if (label == 'EMAIL' && !value.contains('@')) continue;
    if ((label == 'PERSON_NAME' || label == 'ADDRESS') && value.length < 2) {
      continue;
    }
    final leftCut =
        start > 0 && _isAlphaNumeric(text, start - 1) && _isAlphaNumeric(text, start);
    final rightCut =
        end < text.length &&
        _isAlphaNumeric(text, end - 1) &&
        _isAlphaNumeric(text, end);
    if (leftCut || rightCut) continue;
    result.add(ModelSpan(start: start, end: end, label: label, text: value));
  }
  return result;
}

class _RawSpan {
  _RawSpan({required this.start, required this.end, required this.label});

  final int start;
  int end;
  final String label;
}

bool _isTrimLeft(String char) =>
    char.trim().isEmpty || '«"\'\u200e\u200f\u200c'.contains(char);

bool _isTrimRight(String text, int start, int end, String label) {
  final char = text.substring(end - 1, end);
  const trail = '.,;:!?،؛؟»)"\'۔\u200e\u200f\u200c';
  if (!trail.contains(char)) return false;
  if (label == 'PERSON_NAME' && char == '.' && end >= 2) {
    final previous = text.substring(end - 2, end - 1);
    if (RegExp(r'\p{L}', unicode: true).hasMatch(previous) &&
        (end - 2 == start || text.substring(end - 3, end - 2) == ' ')) {
      return false;
    }
  }
  return true;
}

bool _isAlphaNumeric(String text, int offset) =>
    RegExp(r'[\p{L}\p{N}]', unicode: true).hasMatch(
      text.substring(offset, offset + 1),
    );

int _utf8Length(String text) {
  var length = 0;
  for (final rune in text.runes) {
    length += _runeByteLength(rune);
  }
  return length;
}

int _runeByteLength(int rune) {
  if (rune <= 0x7F) return 1;
  if (rune <= 0x7FF) return 2;
  if (rune <= 0xFFFF) return 3;
  return 4;
}
