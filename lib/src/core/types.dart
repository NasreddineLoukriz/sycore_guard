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

  int get length => end - start;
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
