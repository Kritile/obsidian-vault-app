import 'vault_models.dart';
import 'workspace_navigation.dart';

/// Tags in the local parsed catalog. Identity is case insensitive, but
/// unrelated prefixes (workshop vs work) and Cyrillic spellings stay distinct.
String? normalizeVaultTag(String raw) {
  final tag = raw.trim().replaceFirst(RegExp(r'^#'), '').toLowerCase();
  if (!RegExp(r'^[\p{L}\p{N}_-]+(?:/[\p{L}\p{N}_-]+)*$', unicode: true).hasMatch(tag)) {
    return null;
  }
  return tag;
}

const _privateTags = {
  'secret', 'secrets', 'password', 'passwords', 'credential', 'credentials',
  'creditinals', 'пароли', 'секреты',
};

bool _privateTag(String tag) => tag.split('/').any(_privateTags.contains);

Set<String> _visibleTags(ParsedNote note) {
  if (!workspaceNoteVisible(note) || !note.document.isMarkdown) return const {};
  final tags = note.tags.map(normalizeVaultTag).whereType<String>().toSet();
  if (tags.any(_privateTag)) return const {};
  return tags;
}

class VaultTagFacet {
  const VaultTagFacet(this.tag, this.exactCount, this.nestedCount);
  final String tag;
  final int exactCount, nestedCount;
}

class VaultTagFilter {
  const VaultTagFilter(this.tag, {this.includeNested = false});
  final String tag;
  final bool includeNested;

  bool matches(ParsedNote note) {
    final identity = normalizeVaultTag(tag);
    if (identity == null) return false;
    return _visibleTags(note).any((value) =>
      value == identity || (includeNested && value.startsWith('$identity/')));
  }

  static List<VaultTagFacet> facets(Iterable<ParsedNote> notes) {
    final exact = <String, Set<String>>{}, nested = <String, Set<String>>{};
    for (final note in notes) {
      final path = note.document.path;
      for (final tag in _visibleTags(note)) {
        exact.putIfAbsent(tag, () => {}).add(path);
        nested.putIfAbsent(tag, () => {}).add(path);
        var slash = tag.indexOf('/');
        while (slash > 0) {
          nested.putIfAbsent(tag.substring(0, slash), () => {}).add(path);
          slash = tag.indexOf('/', slash + 1);
        }
      }
    }
    final keys = nested.keys.toList()..sort();
    return List.unmodifiable(keys.map((tag) => VaultTagFacet(
      tag, exact[tag]?.length ?? 0, nested[tag]!.length)));
  }
}
