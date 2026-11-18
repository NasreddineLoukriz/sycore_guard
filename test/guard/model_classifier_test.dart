import 'package:flutter_test/flutter_test.dart';
import 'package:sycore_guard/src/core/types.dart';
import 'package:sycore_guard/src/guard/model_classifier.dart';

import '../support/fake_chat.dart';

void main() {
  test('extracts an exact span from a structured model finding', () async {
    final classifier = GuardModelClassifier(
      chat: await fakeChat(['HEALTH: سكري']),
    );

    final result = await classifier.classify('عندي سكري');

    expect(result.isFailClosed, isFalse);
    expect(result.findings, hasLength(1));
    expect(result.findings.single.code, 'HEALTH');
    expect(result.findings.single.start, 5);
    expect(result.findings.single.end, 9);
  });

  test('an unlocatable structured finding fails closed', () async {
    final classifier = GuardModelClassifier(
      chat: await fakeChat(['HEALTH: قيمة غير موجودة']),
    );

    final result = await classifier.classify('رسالة عادية');

    expect(result.isFailClosed, isTrue);
    expect(result.findings, isEmpty);
  });

  test('keeps the rules spans and accepts a model SAFE', () async {
    final classifier = GuardModelClassifier(
      chat: await fakeChat(['The text is SAFE.']),
    );

    final result = await classifier.classify('عندي اكتئاب مشخص');

    expect(result.tier, GuardTier.t2);
    expect(result.isFailClosed, isFalse);
    expect(result.decidedBy, 'model');
    expect(result.findings.map((finding) => finding.code), contains('HEALTH'));
  });

  test('a model block without a span fails closed at T2', () async {
    final classifier = GuardModelClassifier(chat: await fakeChat(['BLOCKED']));

    final result = await classifier.classify('نص عادي');

    expect(result.tier, GuardTier.t2);
    expect(result.isFailClosed, isTrue);
    expect(result.decidedBy, 'model');
  });

  test('a positive verdict keeps the rules findings', () async {
    final classifier = GuardModelClassifier(
      chat: await fakeChat(['It contains personal data.']),
    );

    final result = await classifier.classify('عندي اكتئاب مشخص');

    expect(result.tier, GuardTier.t2);
    expect(result.isFailClosed, isTrue);
    expect(result.findings.map((finding) => finding.code), contains('HEALTH'));
  });

  test('a model failure is reported as retryable', () async {
    final classifier = GuardModelClassifier(
      chat: await fakeChat(['SAFE'], failOnAdd: true),
    );

    final result = await classifier.classify('نص عادي');

    expect(result.isFailClosed, isTrue);
    expect(result.decidedBy, 'model-error');
  });

  test('clean text plus a model SAFE stays T4', () async {
    final classifier = GuardModelClassifier(chat: await fakeChat(['SAFE']));

    final result = await classifier.classify('hello there');

    expect(result.tier, GuardTier.t4);
    expect(result.isFailClosed, isFalse);
    expect(result.findings, isEmpty);
  });
}
