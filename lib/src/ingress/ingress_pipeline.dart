import '../classifier/classifier.dart';
import '../classifier/rules_only.dart';
import '../core/decision.dart';
import '../core/policy.dart';
import '../core/types.dart';
import 'injection.dart';
import 'sanitizers.dart';

/// The ingress path: deterministic sanitizers → injection tripwire → optional
/// classifier → policy.
///
/// Deterministic checks short-circuit everything: a remote-image exfiltration
/// URL or a tool-call envelope blocks without waiting for a model. The rest of
/// the reply is passed through the sanitizer's cleaned copy.
class IngressPipeline {
  IngressPipeline({
    this.policy = GuardPolicy.standard,
    this.classifier = const RulesOnlyIngressClassifier(),
    this.sanitizers = const IngressSanitizers(),
    this.injectionScanner = const InjectionScanner(),
  });

  final GuardPolicy policy;
  final IngressClassifier classifier;
  final IngressSanitizers sanitizers;
  final InjectionScanner injectionScanner;

  Future<GuardDecision> inspect(String text) async {
    if (text.isEmpty) {
      return const GuardDecision(
        direction: GuardDirection.ingress,
        action: GuardAction.allow,
        transformedText: '',
        reason: 'Empty reply.',
        decidedBy: 'rules',
      );
    }

    final report = sanitizers.scan(text);
    final injection = injectionScanner.scan(text);
    final blocking = <Finding>[...report.blocking, ...injection];

    if (blocking.isNotEmpty) {
      return GuardDecision(
        direction: GuardDirection.ingress,
        action: GuardAction.block,
        transformedText: report.sanitizedText,
        findings: <Finding>[...report.findings, ...injection],
        reason: _reasonFor(blocking),
        decidedBy: 'rules',
      );
    }

    IngressClassification verdict;
    try {
      verdict = await classifier.classify(report.sanitizedText);
    } catch (_) {
      if (policy.ingressFailClosed) {
        return GuardDecision(
          direction: GuardDirection.ingress,
          action: GuardAction.block,
          transformedText: report.sanitizedText,
          findings: report.findings,
          reason:
              'The reply classifier could not run, so the reply was blocked.',
          decidedBy: 'classifier-error',
          isFailClosed: true,
        );
      }
      return GuardDecision(
        direction: GuardDirection.ingress,
        action: GuardAction.ask,
        transformedText: report.sanitizedText,
        findings: report.findings,
        reason:
            'The reply classifier could not run; review the reply before '
            'showing it.',
        decidedBy: 'classifier-error',
        isFailClosed: true,
      );
    }

    if (verdict.isUnsafe || verdict.isFailClosed) {
      return GuardDecision(
        direction: GuardDirection.ingress,
        action: GuardAction.block,
        transformedText: report.sanitizedText,
        findings: <Finding>[...report.findings, ...verdict.findings],
        reason: verdict.reason ?? 'The reply was classified as unsafe.',
        decidedBy: verdict.isFailClosed ? 'classifier-error' : 'model',
        isFailClosed: verdict.isFailClosed,
      );
    }

    return GuardDecision(
      direction: GuardDirection.ingress,
      action: GuardAction.allow,
      transformedText: report.sanitizedText,
      findings: report.findings,
      reason: report.findings.isEmpty
          ? 'No ingress issue was found.'
          : 'The reply was sanitized before display.',
      decidedBy: 'rules',
    );
  }

  static String _reasonFor(List<Finding> findings) {
    final codes = findings.map((finding) => finding.code).toSet();
    if (codes.contains('PROMPT_INJECTION')) {
      return 'The reply contains instructions aimed at the assistant.';
    }
    if (codes.contains('EXFIL_LINK')) {
      return 'The reply contains a link that could exfiltrate data.';
    }
    if (codes.contains('TOOL_CALL')) {
      return 'The reply contains tool-call instructions.';
    }
    if (codes.contains('HTML_INJECTION')) {
      return 'The reply contains executable HTML.';
    }
    return 'The reply was blocked by the ingress rules.';
  }
}
