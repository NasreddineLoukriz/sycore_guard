import 'types.dart';

/// The policy engine.
///
/// The policy is **data**, not code: it maps a [GuardTier] to a
/// [GuardAction]. The classifier only reports a tier; the policy decides what
/// to do with it (D6/D7). That is what lets the action table change without
/// retraining a model.
class GuardPolicy {
  const GuardPolicy({
    this.actions = const <GuardTier, GuardAction>{
      GuardTier.t1: GuardAction.block,
      GuardTier.t2: GuardAction.ask,
      GuardTier.t3: GuardAction.pseudonymize,
      GuardTier.t4: GuardAction.allow,
    },
    this.failClosedTier = GuardTier.t2,
    this.ingressFailClosed = true,
    this.supportSelfHarm = true,
  });

  /// The documented default: T1 blocks, T2 asks, T3 pseudonymizes, T4 passes.
  static const GuardPolicy standard = GuardPolicy();

  /// Stricter than the default: own health data also blocks instead of asking.
  /// Useful for regulated deployments that cannot accept an interactive prompt.
  static const GuardPolicy strict = GuardPolicy(
    actions: <GuardTier, GuardAction>{
      GuardTier.t1: GuardAction.block,
      GuardTier.t2: GuardAction.block,
      GuardTier.t3: GuardAction.pseudonymize,
      GuardTier.t4: GuardAction.allow,
    },
  );

  /// Default behaviour plus ingress fail-closed and self-harm support, as
  /// intended for an enterprise deployment.
  static const GuardPolicy enterprise = GuardPolicy();

  final Map<GuardTier, GuardAction> actions;

  /// The minimum tier used when classification fails or is uncertain (D16).
  final GuardTier failClosedTier;

  /// When an ingress classifier fails, block the reply instead of passing it.
  final bool ingressFailClosed;

  /// Pass self-harm messages and ask the host to show support resources (D13).
  final bool supportSelfHarm;

  /// The action for [tier]. An unknown tier fails closed.
  GuardAction actionFor(GuardTier tier) => actions[tier] ?? GuardAction.block;

  /// A copy with a few fields replaced, for hosts that need a one-off policy.
  GuardPolicy copyWith({
    Map<GuardTier, GuardAction>? actions,
    GuardTier? failClosedTier,
    bool? ingressFailClosed,
    bool? supportSelfHarm,
  }) {
    return GuardPolicy(
      actions: actions ?? this.actions,
      failClosedTier: failClosedTier ?? this.failClosedTier,
      ingressFailClosed: ingressFailClosed ?? this.ingressFailClosed,
      supportSelfHarm: supportSelfHarm ?? this.supportSelfHarm,
    );
  }
}
