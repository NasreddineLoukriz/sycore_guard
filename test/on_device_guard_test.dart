import 'package:flutter_test/flutter_test.dart';
import 'package:sycore_guard/src/core/types.dart';
import 'package:sycore_guard/src/on_device_guard.dart';

import 'support/fake_chat.dart';

void main() {
  test('fromChat wires the model stage for both directions', () async {
    final guard = OnDeviceGuard.fromChat(await fakeChat(['SAFE']));

    final egress = await guard.check(
      'hello there',
      direction: GuardDirection.egress,
    );
    expect(egress.action, isNot(GuardAction.block));

    final ingress = await guard.check(
      'a plain reply',
      direction: GuardDirection.ingress,
    );
    expect(ingress.action, isNot(GuardAction.block));
  });

  test('a rules match blocks without asking the model', () async {
    final sessions = <FakeSession>[];
    final guard = OnDeviceGuard.fromChat(
      await fakeChat(['SAFE'], sessions: sessions),
    );

    final decision = await guard.check(
      'my card is 4111 1111 1111 1111',
      direction: GuardDirection.egress,
    );

    expect(decision.action, GuardAction.block);
    expect(sessions.single.queries, isEmpty);
  });

  test('rehydrate restores only the tokens in the host map', () async {
    final guard = OnDeviceGuard.fromChat(await fakeChat(['SAFE']));
    final map = MaskingMap.of(<String, String>{'[PERSON_1]': 'Mary'});

    expect(
      guard.rehydrate('hi [PERSON_1], says [PERSON_2]', map),
      'hi Mary, says [PERSON_2]',
    );
  });
}
