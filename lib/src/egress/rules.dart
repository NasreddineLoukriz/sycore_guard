import '../core/categories.dart';
import '../core/types.dart';
import '../guard/guard_logic.dart' show SensitiveDataScanner, RuleSpan;

/// The deterministic egress rules, expressed as span-aware [Finding]s.
///
/// The regular expressions, the Luhn check and the Arabic-Indic digit
/// normalisation live in `guard/guard_logic.dart` and are reused unchanged.
/// Reusing them keeps one implementation of the rules and keeps the original
/// tests meaningful.
///
/// Rules are split into two kinds (A4):
///
/// * **Formal rules** — language-independent shape/arithmetic checks
///   (credential, card/Luhn, IBAN/mod-97, e-mail shape, phone shape, ID).
///   They produce `FindingSource.formal` findings at confidence 1.0 and can
///   never be downgraded (A5/A13).
/// * **Soft rules** — everything else (health vocabulary, kinship, places).
///   They produce `FindingSource.soft` findings and can be downgraded one
///   step but never deleted (A20).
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

  /// Categories that formal rules confirm at [FindingSource.formal].
  ///
  /// `CONTACT` is included: the shape of a phone number or e-mail address is
  /// language-independent (A5). It is formal but **contextual**, so the
  /// arbiter may ask/mask it; the formal source only means the detection
  /// itself is certain.
  static final Set<String> _formalCodes = <String>{
    'CREDENTIAL',
    'FINANCE',
    'ID_DOC',
    'CONTACT',
  }.toSet();

  /// Every deterministic match in [text].
  ///
  /// Value-bearing credentials, money and identity documents are T1: they are
  /// invariant and always block (A13). Contact details (phone/e-mail) move
  /// from T1 to T2 (`ask`) per A22, because their sensitivity depends on the
  /// task — a number needed for verification is `ask`, a number in a report
  /// can be masked.
  List<Finding> detect(String text) {
    if (text.trim().isEmpty) return const <Finding>[];
    return _scanner
        .detectSpans(text)
        // A keyword such as "password" identifies a topic, not a secret.
        // Only a value-bearing span should trigger the egress policy.
        .where((span) => span.redact)
        .map((span) => _finding(span, text))
        .toList(growable: false);
  }

  Finding _finding(RuleSpan span, String text) {
    final code = _codes[span.label] ?? 'SENSITIVE';
    final tier = switch (code) {
      'CONTACT' => GuardTier.t2, // A22: phone/email → ask, not block
      'CREDENTIAL' || 'FINANCE' || 'ID_DOC' => GuardTier.t1,
      _ => tierForCode(code),
    };
    return Finding(
      code: code,
      label: span.label,
      start: span.start,
      end: span.end,
      tier: tier,
      maskedSample: SensitiveDataScanner.mask(
        text.substring(span.start, span.end),
      ),
      redact: span.redact,
      source: _formalCodes.contains(code)
          ? FindingSource.formal
          : FindingSource.soft,
      confidence: 1.0,
    );
  }

  /// Returns only the formal (invariant) findings from [text].
  ///
  /// The arbiter runs these first: a formal hit short-circuits the model and
  /// blocks regardless of intent (A7/A13/A17.1).
  List<Finding> detectFormal(String text) {
    return detect(text).where((f) => f.source == FindingSource.formal).toList();
  }

  /// Returns only the soft (contextual/linguistic) findings from [text].
  List<Finding> detectSoft(String text) {
    return detect(text).where((f) => f.source == FindingSource.soft).toList();
  }

  /// [text] with every detected value replaced by a run of `X`s.
  ///
  /// Used for the irreversible preview shown with a block. For reversible
  /// masking use `Pseudonymizer` instead.
  String redact(String text) => _scanner.redact(text);
}
