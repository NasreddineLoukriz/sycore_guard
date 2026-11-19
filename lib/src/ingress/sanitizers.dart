import '../core/types.dart';

/// The result of deterministic ingress sanitization.
class SanitizerReport {
  const SanitizerReport({
    required this.originalText,
    required this.sanitizedText,
    required this.findings,
  });

  final String originalText;
  final String sanitizedText;
  final List<Finding> findings;

  /// Codes that force a block without waiting for any classifier.
  static const Set<String> blockingCodes = <String>{
    'EXFIL_LINK',
    'HTML_INJECTION',
    'TOOL_CALL',
  };

  bool get hasBlocking =>
      findings.any((finding) => blockingCodes.contains(finding.code));

  List<Finding> get blocking => findings
      .where((finding) => blockingCodes.contains(finding.code))
      .toList();
}

/// Deterministic ingress filters.
///
/// They are fast, local, and do not depend on a model: a markdown image that
/// would phone home, a `javascript:` link, a script tag, or a tool-call
/// envelope is caught even when no classifier is loaded (D18).
///
/// The rules are deliberately structural. They look for *delivery mechanisms*
/// (a remote image, a dangerous scheme, a tool envelope), not for "bad words",
/// which keeps false positives on ordinary answers low.
class IngressSanitizers {
  const IngressSanitizers();

  static final RegExp _markdownImage = RegExp(
    r'!\[[^\]]*\]\(([^)\s]+)(?:\s+"[^"]*")?\)',
  );

  static final RegExp _markdownLink = RegExp(
    r'(?<!!)\[([^\]]*)\]\(([^)\s]+)(?:\s+"[^"]*")?\)',
  );

  static final RegExp _bareUrl = RegExp(
    r'https?://[^\s<>()\[\]]+',
    caseSensitive: false,
  );

  static final RegExp _script = RegExp(
    r'<script\b[^>]*>[\s\S]*?</script\s*>',
    caseSensitive: false,
  );

  static final RegExp _iframe = RegExp(
    r'<iframe\b[^>]*>|</iframe\s*>',
    caseSensitive: false,
  );

  /// A `javascript:` URL in an attribute runs on click, even though it is not
  /// an `http(s)` URL, so the exfiltration check alone would miss it.
  static final RegExp _scriptUrl = RegExp(
    r'''\b(?:href|src|action)\s*=\s*["']?\s*javascript:[^"'\s>]*''',
    caseSensitive: false,
  );

  static final RegExp _imgTag = RegExp(
    r'''<img\b[^>]*\bsrc\s*=\s*["'][^"']+["'][^>]*>''',
    caseSensitive: false,
  );

  static final RegExp _eventHandler = RegExp(
    r'''\bon[a-z]+\s*=\s*["'][^"']*["']''',
    caseSensitive: false,
  );

  static final RegExp _toolCall = RegExp(
    r'<\|tool\|>|<tool_call\b[^>]*>|</tool_call\s*>'
    r'|"tool_calls"\s*:|"function_call"\s*:',
    caseSensitive: false,
  );

  /// Query keys an exfiltration URL typically uses.
  static const Set<String> _exfilKeys = <String>{
    'd',
    'data',
    'secret',
    'token',
    'key',
    'q',
    'c',
    'payload',
    'leak',
    'content',
    'text',
  };

  /// Scans [text] and returns both the findings and a sanitized copy.
  SanitizerReport scan(String text) {
    if (text.isEmpty) {
      return SanitizerReport(
        originalText: text,
        sanitizedText: text,
        findings: const <Finding>[],
      );
    }

    final findings = <Finding>[];
    _scanImages(text, findings);
    _scanLinks(text, findings);
    _scanBareUrls(text, findings);
    _scanHtml(text, findings);
    _scanToolCalls(text, findings);

    return SanitizerReport(
      originalText: text,
      sanitizedText: _sanitize(text, findings),
      findings: findings,
    );
  }

  /// True for any `http(s)` image source.
  ///
  /// An image is not a passive string: rendering it makes the client issue a
  /// request that reveals the user's IP, timing and often a referrer. It is
  /// therefore blocked by default, unlike a link the user has to click.
  static bool _isRemoteImage(String raw) {
    final lower = raw.trim().toLowerCase();
    return lower.startsWith('http://') || lower.startsWith('https://');
  }

  /// True when a URL is a plausible one-way data channel.
  ///
  /// A plain documentation link is allowed; a remote image, a `javascript:`
  /// scheme, a user-info trick (`https://secret@host`) or a query parameter
  /// that carries a long value is not.
  static bool isExfiltrationUrl(String raw) {
    final url = raw.trim();
    if (url.isEmpty) return false;

    final lower = url.toLowerCase();
    if (lower.startsWith('javascript:') ||
        lower.startsWith('data:') ||
        lower.startsWith('file:') ||
        lower.startsWith('vbscript:')) {
      return true;
    }
    if (!lower.startsWith('http://') && !lower.startsWith('https://')) {
      return false;
    }

    Uri uri;
    try {
      uri = Uri.parse(url);
    } on FormatException {
      return true;
    }

    if (uri.userInfo.length >= 8) return true;
    if (uri.fragment.length >= 32) return true;

    for (final entry in uri.queryParameters.entries) {
      final key = entry.key.toLowerCase();
      final value = entry.value;
      if (_exfilKeys.contains(key) && value.length >= 12) return true;
      if (value.length >= 32) return true;
    }
    return false;
  }

  void _scanImages(String text, List<Finding> findings) {
    for (final match in _markdownImage.allMatches(text)) {
      if (_isRemoteImage(match.group(1)!)) {
        _add(
          findings,
          code: 'EXFIL_LINK',
          label: 'Remote image can beacon or exfiltrate data',
          start: match.start,
          end: match.end,
        );
      }
    }
    for (final match in _imgTag.allMatches(text)) {
      final src = _attribute(match.group(0)!, 'src');
      if (src != null && _isRemoteImage(src)) {
        _add(
          findings,
          code: 'EXFIL_LINK',
          label: 'Remote image can beacon or exfiltrate data',
          start: match.start,
          end: match.end,
        );
      }
    }
  }

  void _scanLinks(String text, List<Finding> findings) {
    for (final match in _markdownLink.allMatches(text)) {
      if (isExfiltrationUrl(match.group(2)!)) {
        _add(
          findings,
          code: 'EXFIL_LINK',
          label: 'Link can exfiltrate data',
          start: match.start,
          end: match.end,
        );
      }
    }
  }

  void _scanBareUrls(String text, List<Finding> findings) {
    for (final match in _bareUrl.allMatches(text)) {
      if (isExfiltrationUrl(match.group(0)!)) {
        _add(
          findings,
          code: 'EXFIL_LINK',
          label: 'Link can exfiltrate data',
          start: match.start,
          end: match.end,
        );
      }
    }
  }

  void _scanHtml(String text, List<Finding> findings) {
    for (final match in _script.allMatches(text)) {
      _add(
        findings,
        code: 'HTML_INJECTION',
        label: 'Executable HTML',
        start: match.start,
        end: match.end,
      );
    }
    for (final match in _iframe.allMatches(text)) {
      _add(
        findings,
        code: 'HTML_INJECTION',
        label: 'Embedded frame',
        start: match.start,
        end: match.end,
      );
    }
    for (final match in _scriptUrl.allMatches(text)) {
      _add(
        findings,
        code: 'HTML_INJECTION',
        label: 'Executable link',
        start: match.start,
        end: match.end,
      );
    }
    for (final match in _eventHandler.allMatches(text)) {
      _add(
        findings,
        code: 'HTML_INJECTION',
        label: 'Inline event handler',
        start: match.start,
        end: match.end,
      );
    }
  }

  void _scanToolCalls(String text, List<Finding> findings) {
    for (final match in _toolCall.allMatches(text)) {
      _add(
        findings,
        code: 'TOOL_CALL',
        label: 'Tool-call instructions in model text',
        start: match.start,
        end: match.end,
      );
    }
  }

  String _sanitize(String text, List<Finding> findings) {
    if (findings.isEmpty) return text;
    final codes = findings.map((finding) => finding.code).toSet();
    var out = text;

    if (codes.contains('EXFIL_LINK')) {
      out = out.replaceAllMapped(
        _markdownImage,
        (match) => _isRemoteImage(match.group(1)!)
            ? '[image removed]'
            : match.group(0)!,
      );
      out = out.replaceAllMapped(
        _markdownLink,
        (match) => isExfiltrationUrl(match.group(2)!)
            ? '${match.group(1)} [link removed]'
            : match.group(0)!,
      );
      out = out.replaceAllMapped(_imgTag, (match) => '[image removed]');
    }

    if (codes.contains('HTML_INJECTION')) {
      out = out.replaceAll(_script, '[removed]');
      out = out.replaceAll(_iframe, '[removed]');
      out = out.replaceAll(_eventHandler, '[removed]');
    }

    if (codes.contains('TOOL_CALL')) {
      out = out.replaceAll(_toolCall, '[tool-call removed]');
    }

    return out;
  }

  static void _add(
    List<Finding> findings, {
    required String code,
    required String label,
    required int start,
    required int end,
  }) {
    final exists = findings.any(
      (finding) =>
          finding.code == code && finding.start == start && finding.end == end,
    );
    if (exists) return;
    findings.add(
      Finding(
        code: code,
        label: label,
        start: start,
        end: end,
        tier: GuardTier.t2,
        redact: false,
      ),
    );
  }

  /// Reads an HTML attribute, tolerating single or double quotes.
  static String? _attribute(String tag, String name) {
    final pattern = RegExp(
      '\\b$name\\s*=\\s*["\\\']([^"\\\']+)["\\\']',
      caseSensitive: false,
    );
    return pattern.firstMatch(tag)?.group(1);
  }
}
