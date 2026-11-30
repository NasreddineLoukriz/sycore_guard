import 'package:flutter_test/flutter_test.dart';
import 'package:sycore_guard/sycore_guard.dart';

void main() {
  test(
    'the ar-DZ pack is an explicit, optional degraded-mode detector',
    () async {
      const text = 'أختي مريم عندها سكري';

      final packed = await const RulesOnlyClassifier().classify(text);
      expect(packed.findings, isNotEmpty);
      expect(const ArDzLocalePack().locale, 'ar-DZ');

      final withoutPacks = await const RulesOnlyClassifier(
        localePacks: <LocalePack>[],
      ).classify(text);
      expect(withoutPacks.findings, isEmpty);
      expect(withoutPacks.tier, GuardTier.t4);
    },
  );

  test(
    'formal checks remain active when no locale pack is configured',
    () async {
      final guard = SycoreGuard(
        classifier: const RulesOnlyClassifier(localePacks: <LocalePack>[]),
      );
      final decision = await guard.check(
        'My card is 4111 1111 1111 1111',
        direction: GuardDirection.egress,
      );

      expect(decision.action, GuardAction.block);
      expect(decision.reasonCode, GuardReason.invariantBlocked);
    },
  );
}
