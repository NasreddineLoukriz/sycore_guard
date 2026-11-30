/// Core, dependency-free types shared by the egress and ingress pipelines.
///
/// Nothing in this file imports Flutter or a transport: the package can run on
/// a server, in a CLI, or inside a Flutter app without pulling a platform.
library;

/// The direction a check runs in.
enum GuardDirection {
  /// Before the text leaves the device: protects the user's data.
  egress,

  /// After a model replies: protects the user and the app from the reply.
  ingress,
}

/// What the guard tells the host to do with the text.
enum GuardAction {
  /// Send/show the text unchanged.
  allow,

  /// Replace the sensitive values with irreversible `X` runs.
  redact,

  /// Replace the sensitive values with reversible tokens (`[PERSON_1]`).
  pseudonymize,

  /// Ask the user before sending; the decision carries a masked preview and a
  /// [MaskingMap] so the host can send it after consent.
  ask,

  /// Do not send/show the text.
  block,
}

/// The risk tier from `docs/03-السياسة-والبيانات.md`.
///
/// Declaration order is the risk order: `t1` is the most severe and `t4` the
/// least. Use [GuardTierRank.rank] when comparing.
enum GuardTier { t1, t2, t3, t4 }

/// Where a [Finding] came from.
///
/// The arbiter treats the sources differently (A4/A5/A17):
///
/// * [formal] — arithmetic or shape checks that are language-independent
///   (Luhn, IBAN, e-mail shape, phone shape). They cannot be downgraded.
/// * [soft] — linguistic rules from a locale pack. They are optional and can
///   be downgraded one step, never deleted (A20).
/// * [model] — a finding returned by the LLM. On its own it is capped at
///   `ask` (A19).
/// * [host] — a finding supplied by the host (reserved for signed policies).
enum FindingSource { formal, soft, model, host }

/// The reason a [GuardDecision] was produced, as a stable machine code.
///
/// A host renders its own localised message from this code; [GuardDecision.reason]
/// is English diagnostics only (A1/A2).
enum GuardReason {
  /// No reason is attached (used by the empty `GuardDecision` defaults).
  none,

  /// The text is safe for this policy.
  allowed,

  /// The message was empty; there is nothing to send.
  emptyMessage,

  /// A self-harm signal was found: the text passes and the host should show
  /// local support resources (D13).
  selfHarmSupport,

  /// A deterministic invariant category (credential, money, identity) was
  /// found: block, regardless of intent or model opinion (A13/A17.1).
  invariantBlocked,

  /// A policy other than the invariant rule blocked the text (for example,
  /// strict policy or a fail-closed block).
  policyBlocked,

  /// A contextual value is present and the intent is unknown: ask, with a
  /// masked preview (A17.3/A22).
  contextualNeedsIntent,

  /// The host explicitly consented to send the contextual value (A23).
  contextualConsentGranted,

  /// A contextual value was replaced with a reversible token because the task
  /// does not need the original (A22).
  contextualMasked,

  /// Health data needs confirmation (T2).
  healthNeedsConfirmation,

  /// Personal data was replaced with reversible tokens (T3).
  personalDataMasked,

  /// A soft rule was downgraded one step after an explicit high-confidence
  /// model denial; the finding is kept (A20).
  softDowngraded,

  /// A model-only finding is capped at `ask` (A19).
  modelOnlyHeld,

  /// The classifier failed or could not ground its output, so the text is
  /// held fail-closed (A25/A41).
  failClosed,

  /// The classifier could not run at all.
  classifierError,

  /// The policy asked for irreversible redaction.
  redacted,

  /// The ingress rules blocked the reply.
  ingressBlocked,

  /// The ingress pipeline sanitized the reply before display.
  ingressSanitized,

  /// The ingress classifier failed and the reply was blocked.
  ingressClassifierError,

  /// Generic block from the ingress path.
  ingressHeld,
}

/// What the user is trying to do with this message.
///
/// Intent is a **per-call** input (A3), never a property of the guard. The host
/// may declare it explicitly; otherwise the LLM can infer it in the same
/// structured call (A9/A39). It never overrides an invariant category (A13).
enum GuardIntent {
  /// Ordinary conversation.
  chat,

  /// Reporting abuse/spam; the value itself is usually not needed.
  report,

  /// Verifying a value (is this number a scam?); the value is needed.
  verify,

  /// Code review or a technical task.
  code,

  /// Anything else; treated as ambiguous and asks.
  other,
}

/// Consent supplied by the host after the user approved an `ask` (A23).
enum Consent {
  /// The user allowed the contextual values to be sent unmasked.
  allowContextual,
}

/// Ranking helpers for [GuardTier]. A smaller [rank] is more severe, so
/// `t1` (1) wins over `t4` (4).
extension GuardTierRank on GuardTier {
  int get rank => index + 1;

  /// True for every tier that carries data worth protecting.
  bool get isSensitive => this != GuardTier.t4;

  /// The more severe of two tiers.
  GuardTier mostSevere(GuardTier other) => rank <= other.rank ? this : other;
}

/// One detection and where it sits in the text.
///
/// `start`/`end` are offsets into the original string. `code` is the stable,
/// machine-readable category (`CREDENTIAL`, `CONTACT`, `HEALTH`,
/// `PERSON_NAMED`, `LOCATION`, `PROMPT_INJECTION`, `EXFIL_LINK`, …), while
/// [label] is what a UI can show to a person.
class Finding {
  const Finding({
    required this.code,
    required this.label,
    required this.start,
    required this.end,
    required this.tier,
    this.maskedSample = '',
    this.redact = true,
    this.source = FindingSource.soft,
    this.confidence = 1.0,
  });

  /// Stable category code. Never localised.
  final String code;

  /// Human readable category, e.g. `Phone number`.
  final String label;

  /// Offsets into the original text.
  final int start;
  final int end;

  /// Risk tier. Ingress findings use [GuardTier.t2] as a neutral value: ingress
  /// decisions are driven by [GuardAction], not by the egress tier table.
  final GuardTier tier;

  /// A redacted hint (`j•••••`) safe to show or log.
  final String maskedSample;

  /// False for a keyword that names a category without carrying a secret
  /// (`password`, `passport`): the word is not replaced, only the value after
  /// it.
  final bool redact;

  /// Which detector produced this finding (A4).
  final FindingSource source;

  /// 0..1 confidence of the detector. Formal rules are 1.0; soft rules and the
  /// model report their own value, which the arbiter consumes (A33).
  final double confidence;

  int get length => end - start;

  /// True when [other] covers exactly the same span and code.
  bool sameSpan(Finding other) =>
      code == other.code && start == other.start && end == other.end;

  /// True when the two spans overlap at all.
  bool overlaps(Finding other) => start < other.end && other.start < end;

  /// A copy with a few fields replaced.
  Finding copyWith({
    String? code,
    String? label,
    int? start,
    int? end,
    GuardTier? tier,
    String? maskedSample,
    bool? redact,
    FindingSource? source,
    double? confidence,
  }) {
    return Finding(
      code: code ?? this.code,
      label: label ?? this.label,
      start: start ?? this.start,
      end: end ?? this.end,
      tier: tier ?? this.tier,
      maskedSample: maskedSample ?? this.maskedSample,
      redact: redact ?? this.redact,
      source: source ?? this.source,
      confidence: confidence ?? this.confidence,
    );
  }
}

/// The reversible dictionary produced by pseudonymization.
///
/// **The guard never encrypts or stores this map** (D17/D24). It returns it to
/// the host, which is responsible for encrypting it (for example with SyCore)
/// and for keeping it for the duration of the conversation only.
class MaskingMap {
  const MaskingMap.empty() : _entries = const <String, String>{};

  MaskingMap.of(Map<String, String> entries)
    : _entries = Map<String, String>.unmodifiable(entries);

  final Map<String, String> _entries;

  /// `{ "[PERSON_1]": "مريم" }`.
  Map<String, String> get entries => _entries;

  bool get isEmpty => _entries.isEmpty;
  bool get isNotEmpty => _entries.isNotEmpty;
  int get length => _entries.length;

  String? operator [](String token) => _entries[token];

  /// Stable JSON shape so a host can persist the map (encrypted) and resume a
  /// conversation later.
  Map<String, Object?> toJson() => <String, Object?>{'v': 1, 'pairs': _entries};

  /// A map containing [other] and this map, with this map's entries winning on
  /// a token collision.
  MaskingMap merge(MaskingMap other) {
    if (other.isEmpty) return this;
    if (isEmpty) return other;
    return MaskingMap.of(<String, String>{...other._entries, ..._entries});
  }

  /// The first token whose value is [value], or null.
  String? tokenFor(String value) {
    for (final entry in _entries.entries) {
      if (entry.value == value) return entry.key;
    }
    return null;
  }

  factory MaskingMap.fromJson(Map<String, Object?> json) {
    final pairs = json['pairs'];
    if (pairs is! Map) return const MaskingMap.empty();
    final entries = <String, String>{};
    pairs.forEach((Object? key, Object? value) {
      if (key is String && value is String && key.isNotEmpty) {
        entries[key] = value;
      }
    });
    return MaskingMap.of(entries);
  }

  @override
  String toString() => 'MaskingMap(${_entries.length} entries)';
}
