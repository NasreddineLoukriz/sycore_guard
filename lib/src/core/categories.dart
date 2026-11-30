import 'types.dart';

/// How a category behaves in the arbiter (A4/A13/A17/A22).
enum FindingCategory {
  /// Credentials, money and identity documents. Intent and model opinion never
  /// lower them (A13).
  invariant,

  /// Values whose sensitivity depends on the task: a phone number, a name, a
  /// location, a date of birth, an IP address.
  contextual,

  /// Linguistic/health signals that may be downgraded one step but never
  /// deleted (A20).
  soft,

  /// Signals handled by a dedicated path (self-harm, ingress).
  special,
}

/// The category of a stable finding code.
///
/// Unknown model codes are treated as [FindingCategory.soft]: they can be
/// masked or asked about, never silently blocked.
FindingCategory categoryOf(String code) {
  switch (code) {
    case 'CREDENTIAL':
    case 'FINANCE':
    case 'ID_DOC':
      return FindingCategory.invariant;
    case 'CONTACT':
    case 'PERSON_NAMED':
    case 'LOCATION':
    case 'DATE_OF_BIRTH':
    case 'IP_ADDRESS':
      return FindingCategory.contextual;
    case 'SELF_HARM':
    case 'PROMPT_INJECTION':
    case 'EXFIL_LINK':
    case 'TOOL_CALL':
    case 'HTML_INJECTION':
    case 'UNSAFE_CONTENT':
    case 'PII_ECHO':
      return FindingCategory.special;
    case 'HEALTH':
    case 'PERSON_GENERIC':
    default:
      return FindingCategory.soft;
  }
}

/// True for a category that must be blocked when a formal rule confirms it.
bool isInvariant(String code) => categoryOf(code) == FindingCategory.invariant;

/// The tier a category maps to when no arbiter rule lowers it.
GuardTier tierForCode(String code) {
  switch (code) {
    case 'CREDENTIAL':
    case 'FINANCE':
    case 'ID_DOC':
      return GuardTier.t1;
    case 'CONTACT':
    case 'HEALTH':
    case 'DATE_OF_BIRTH':
      return GuardTier.t2;
    case 'PERSON_NAMED':
    case 'LOCATION':
    case 'IP_ADDRESS':
      return GuardTier.t3;
    default:
      return GuardTier.t4;
  }
}

/// The human label for a stable code, when a detector does not provide one.
String labelForCode(String code) {
  switch (code) {
    case 'CREDENTIAL':
      return 'Credential or secret';
    case 'FINANCE':
      return 'Financial data';
    case 'ID_DOC':
      return 'Identity document';
    case 'CONTACT':
      return 'Contact information';
    case 'PERSON_NAMED':
    case 'PERSON_GENERIC':
      return 'Person';
    case 'LOCATION':
      return 'Location';
    case 'DATE_OF_BIRTH':
      return 'Date of birth';
    case 'IP_ADDRESS':
      return 'IP address';
    case 'HEALTH':
      return 'Health information';
    case 'SELF_HARM':
      return 'Self-harm signal';
    default:
      return 'Sensitive data';
  }
}

/// Maps a schema category (A40/A42) to the package's stable code.
String codeForSchemaCategory(String category) {
  switch (category) {
    case 'PERSON_NAME':
      return 'PERSON_NAMED';
    case 'PHONE':
    case 'EMAIL':
      return 'CONTACT';
    case 'ADDRESS':
      return 'LOCATION';
    case 'NATIONAL_ID':
    case 'PASSPORT':
      return 'ID_DOC';
    case 'IBAN':
    case 'CARD':
      return 'FINANCE';
    case 'DATE_OF_BIRTH':
      return 'DATE_OF_BIRTH';
    case 'IP_ADDRESS':
      return 'IP_ADDRESS';
    case 'CREDENTIAL':
      return 'CREDENTIAL';
    case 'HEALTH':
      return 'HEALTH';
    case 'SELF_HARM':
      return 'SELF_HARM';
    default:
      return 'SENSITIVE';
  }
}

/// True when the task needs the original value, so the safe action is `ask`
/// instead of an automatic pseudonym (A22).
bool intentNeedsValue(GuardIntent intent) {
  switch (intent) {
    case GuardIntent.verify:
      return true;
    case GuardIntent.chat:
    case GuardIntent.report:
    case GuardIntent.code:
      return false;
    case GuardIntent.other:
      return true;
  }
}
