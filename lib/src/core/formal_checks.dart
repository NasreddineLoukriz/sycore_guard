/// Language-independent arithmetic checks used by the formal rules.
library;

/// Whether [value] passes the Luhn checksum.
///
/// The digits are read from [value]; separators are ignored. A value outside
/// the 13–19 digit card range is not a card.
bool luhnValid(String value) {
  final digits = value.replaceAll(RegExp(r'[^0-9]'), '');
  if (digits.length < 13 || digits.length > 19) return false;
  var sum = 0;
  var doubleDigit = false;
  for (var index = digits.length - 1; index >= 0; index--) {
    var digit = digits.codeUnitAt(index) - 0x30;
    if (doubleDigit) {
      digit *= 2;
      if (digit > 9) digit -= 9;
    }
    sum += digit;
    doubleDigit = !doubleDigit;
  }
  return sum % 10 == 0;
}

/// Whether [value] looks like an IBAN: two letters, two check digits and at
/// least ten alphanumerics, with a valid mod-97 checksum.
bool ibanValid(String value) {
  final compact = value.replaceAll(RegExp(r'\s'), '').toUpperCase();
  if (!RegExp(r'^[A-Z]{2}[0-9]{2}[A-Z0-9]{10,30}$').hasMatch(compact)) {
    return false;
  }
  final rearranged = compact.substring(4) + compact.substring(0, 4);
  var remainder = 0;
  for (final unit in rearranged.codeUnits) {
    final text = unit >= 0x41 && unit <= 0x5A
        ? (unit - 0x41 + 10).toString()
        : String.fromCharCode(unit);
    for (final digit in text.codeUnits) {
      remainder = (remainder * 10 + (digit - 0x30)) % 97;
    }
  }
  return remainder == 1;
}
