import '../core/types.dart';
import '../guard/guard_logic.dart' show SensitiveDataScanner;

/// The deterministic egress rules, expressed as span-aware [Finding]s.
///
/// The regular expressions, the Luhn check and the Arabic-Indic digit
/// normalisation live in `guard/guard_logic.dart` and are reused unchanged.
/// Reusing them keeps one implementation of the rules and keeps the original
/// tests meaningful.
class EgressRules {
  const EgressRules([this._scanner = const SensitiveDataScanner()]);

  final SensitiveDataScanner _scanner;

  /// Maps the human labels of the scanner to stable category codes.
  static const Map<String, String> _codes = <String, String>{
    'Phone number': 'CONTACT',
    'Email address': 'CONTACT',
    'Payment card number': 'FINANCE',
    'Bank account (IBAN)': 'FINANCE',
    'Government ID number': 'ID_DOC',
    'Government ID reference': 'ID_DOC',
    'Credential or secret': 'CREDENTIAL',
  };

  /// Every deterministic match in [text].
  ///
  /// Value-bearing credentials, money, identity documents and contact details
  /// are T1: they have no legitimate use in a prompt, so the default policy
  /// blocks them (D10). Category keywords without values are ignored.
  List<Finding> detect(String text) {
    if (text.trim().isEmpty) return const <Finding>[];
    return _scanner
        .detectSpans(text)
        // A keyword such as "password" identifies a topic, not a secret.
        // Only a value-bearing span should trigger the T1 egress policy.
        .where((span) => span.redact)
        .map(
          (span) => Finding(
            code: _codes[span.label] ?? 'SENSITIVE',
            label: span.label,
            start: span.start,
            end: span.end,
            tier: GuardTier.t1,
            maskedSample: SensitiveDataScanner.mask(
              text.substring(span.start, span.end),
            ),
            redact: span.redact,
          ),
        )
        .toList(growable: false);
  }

  /// [text] with every detected value replaced by a run of `X`s.
  ///
  /// Used for the irreversible preview shown with a block. For reversible
  /// masking use `Pseudonymizer` instead.
  String redact(String text) => _scanner.redact(text);
}
