import 'dart:convert';

import 'package:markdown/markdown.dart' as md;

/// Mirror flutter_markdown_plus's GFM parse and checkbox creation order.
/// Its list item bullet is built on element exit, after nested items.
List<bool> renderedCheckboxStates(String rendered) {
  final document = md.Document(extensionSet: md.ExtensionSet.gitHubFlavored, encodeHtml: false);
  final nodes = document.parseLines(const LineSplitter().convert(rendered));
  final result = <bool>[];
  void visit(md.Node node) {
    if (node is! md.Element) return;
    final children = node.children ?? const <md.Node>[];
    for (final child in children) {
      visit(child);
    }
    if (node.tag == 'li' && children.isNotEmpty) {
      final first = children.first;
      if (first is md.Element && first.attributes['type'] == 'checkbox') {
        result.add(first.attributes.containsKey('checked'));
      }
    }
  }
  for (final node in nodes) {
    visit(node);
  }
  return result;
}

/// Prove the source marker by changing only that character in a temporary
/// string and parsing with the same renderer. Literal/code markers cannot
/// masquerade as tasks, and nested task order matches the actual widget.
/// Bound work for very large documents; caller can fall back to text editing.
int? resolveRenderedCheckboxMarker(String raw, int ordinal, bool checked,
    String Function(String) convert) {
  if (raw.length > 256000 || ordinal < 0) return null;
  final baseline = renderedCheckboxStates(convert(raw));
  if (ordinal >= baseline.length || baseline[ordinal] == checked) return null;
  final candidates = RegExp(r'\[[ xX]\]').allMatches(raw).toList();
  if (candidates.length > 256) return null;
  // Try the approximate ordinal first; most ordinary lists take two parses.
  final ordered = [...candidates];
  if (ordinal < ordered.length) ordered.insert(0, ordered.removeAt(ordinal));
  for (final match in ordered) {
    final index = match.start + 1;
    final current = raw[index] != ' ';
    if (current == checked) continue;
    final trial = raw.replaceRange(index, index + 1, checked ? 'x' : ' ');
    final after = renderedCheckboxStates(convert(trial));
    if (after.length != baseline.length || after[ordinal] != checked) continue;
    var anyOther = false;
    for (var i = 0; i < after.length; i++) {
      if (i != ordinal && after[i] != baseline[i]) {
        anyOther = true;
        break;
      }
    }
    if (!anyOther) return index;
  }
  return null;
}
