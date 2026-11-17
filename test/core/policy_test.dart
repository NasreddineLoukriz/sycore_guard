import 'package:flutter_test/flutter_test.dart';
import 'package:sycore_guard/sycore_guard.dart';

void main() {
  group('GuardPolicy', () {
    test('standard maps the four tiers to the documented actions', () {
      const policy = GuardPolicy.standard;
      expect(policy.actionFor(GuardTier.t1), GuardAction.block);
      expect(policy.actionFor(GuardTier.t2), GuardAction.ask);
      expect(policy.actionFor(GuardTier.t3), GuardAction.pseudonymize);
      expect(policy.actionFor(GuardTier.t4), GuardAction.allow);
    });

    test('strict blocks T2 instead of asking', () {
      const policy = GuardPolicy.strict;
      expect(policy.actionFor(GuardTier.t1), GuardAction.block);
      expect(policy.actionFor(GuardTier.t2), GuardAction.block);
      expect(policy.actionFor(GuardTier.t3), GuardAction.pseudonymize);
      expect(policy.actionFor(GuardTier.t4), GuardAction.allow);
    });

    test('a smaller rank is more severe', () {
      expect(GuardTier.t1.rank < GuardTier.t2.rank, isTrue);
      expect(GuardTier.t1.mostSevere(GuardTier.t3), GuardTier.t1);
      expect(GuardTier.t4.mostSevere(GuardTier.t2), GuardTier.t2);
      expect(GuardTier.t3.mostSevere(GuardTier.t3), GuardTier.t3);
    });
  });

  group('MaskingMap', () {
    test('round-trips through JSON', () {
      final map = MaskingMap.of(<String, String>{
        '[PERSON_1]': 'مريم',
        '[HEALTH_1]': 'سكري',
      });
      final restored = MaskingMap.fromJson(map.toJson());
      expect(restored.entries, map.entries);
      expect(restored.length, 2);
    });

    test('is unmodifiable', () {
      final map = MaskingMap.of(<String, String>{'[PERSON_1]': 'مريم'});
      expect(
        () => map.entries['[PERSON_2]'] = 'علي',
        throwsA(isA<UnsupportedError>()),
      );
    });

    test('ignores malformed JSON instead of throwing', () {
      expect(MaskingMap.fromJson(<String, Object?>{}).isEmpty, isTrue);
      expect(
        MaskingMap.fromJson(<String, Object?>{
          'pairs': <Object?>[1, 2, 3],
        }).isEmpty,
        isTrue,
      );
    });
  });
}
