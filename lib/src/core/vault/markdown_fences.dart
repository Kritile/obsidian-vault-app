/// A top-level Markdown fenced code block with source offsets.
/// Unclosed fences are returned as literal code, never interactive views.
class MarkdownFence {
  const MarkdownFence(
    this.start,
    this.end,
    this.body,
    this.language,
    this.closed,
  );
  final int start, end;
  final String body, language;
  final bool closed;
  bool get isDataview =>
      closed && (language == 'dataview' || language == 'dataviewjs');
}

/// Match only actual top-level fenced blocks. Inner shorter fences are text,
/// as are escaped/indented fences and inline backticks. This is intentionally
/// conservative rather than executing any embedded Markdown scripts.
List<MarkdownFence> markdownFences(String source) {
  final opener = RegExp(r'^ {0,3}(`{3,}|~{3,})[ \t]*(.*)$');
  final lines = RegExp(r'[^\r\n]*(?:\r\n|\n|\r|$)');
  final result = <MarkdownFence>[];
  String? marker;
  var start = 0;
  var bodyStart = 0;
  var language = '';
  for (final match in lines.allMatches(source)) {
    if (match.start == match.end) continue;
    final line = match.group(0)!.replaceFirst(RegExp(r'[\r\n]+$'), '');
    if (marker == null) {
      final opening = opener.firstMatch(line);
      if (opening == null) continue;
      final candidate = opening[1]!;
      final info = opening[2]!.trim();
      if (candidate.startsWith('`') && info.contains('`')) continue;
      marker = candidate;
      language = info.toLowerCase();
      start = match.start;
      bodyStart = match.end;
    } else {
      final close = RegExp(
        '^ {0,3}${RegExp.escape(marker[0])}{${marker.length},}[ \\t]*\$',
      );
      if (close.hasMatch(line)) {
        result.add(
          MarkdownFence(
            start,
            match.end,
            source.substring(bodyStart, match.start),
            language,
            true,
          ),
        );
        marker = null;
      }
    }
  }
  if (marker != null) {
    result.add(
      MarkdownFence(
        start,
        source.length,
        source.substring(bodyStart),
        language,
        false,
      ),
    );
  }
  return result;
}

/// Replace code fence text with spaces while preserving line positions for
/// task editing and link/tag extraction.
String markdownWithoutFenceContent(String source) {
  final result = StringBuffer();
  var offset = 0;
  for (final fence in markdownFences(source)) {
    result.write(source.substring(offset, fence.start));
    result.write(
      source
          .substring(fence.start, fence.end)
          .replaceAll(RegExp(r'[^\r\n]'), ' '),
    );
    offset = fence.end;
  }
  result.write(source.substring(offset));
  return result.toString();
}
