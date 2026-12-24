import 'dart:convert';
import 'dart:typed_data';

import 'markdown_fences.dart';
import 'vault_models.dart';

const workspacePinsKey = '__vellum_workspace_pins_v1__';

String _fold(String value) => value.toLowerCase().replaceAll('ё', 'е');
String _basename(String value) => value.split('/').last;
String _withoutNoteExtension(String value) =>
    value.replaceFirst(RegExp(r'\.(?:md|base)$', caseSensitive: false), '');

/// Exclude known sensitive/internal areas from discovery and diagnostic previews.
/// The normal vault browser remains unchanged and can open user files.
bool workspaceVisiblePath(String path) {
  final parts = path.replaceAll('\\', '/').toLowerCase().split('/');
  const excluded = {
    'archive', 'creditinals', 'credentials', 'credential', 'secrets',
    'passwords', 'пароли', 'секреты',
  };
  return parts.isNotEmpty &&
      parts.every((part) => part.isNotEmpty &&
          !part.startsWith('.') && !excluded.contains(part) &&
          part != '..' && !part.contains('\u0000'));
}

bool workspaceNoteVisible(ParsedNote note) =>
    workspaceVisiblePath(note.document.path) &&
    !note.document.remoteOnly &&
    !note.document.metadataOnly &&
    !note.tags.any((tag) => {
      'secret', 'secrets', 'password', 'passwords', 'credentials',
    }.contains(tag.toLowerCase()));

/// A deterministic, read-only snapshot of note references and known files.
enum VaultLinkState { resolved, missing, ambiguous, ignored }

class VaultLinkLookup {
  const VaultLinkLookup(this.state, {this.path});
  final VaultLinkState state;
  final String? path;
}

class VaultLinkCatalog {
  VaultLinkCatalog(Iterable<ParsedNote> notes, Iterable<VaultDocument> documents) {
    for (final document in documents) {
      _addDocument(document.path);
    }
    for (final note in notes) {
      final path = note.document.path;
      _addDocument(path);
      for (final key in [note.title, ...note.aliases]) {
        if (key.trim().isNotEmpty) {
          _add(_names, _withoutNoteExtension(key.trim()).toLowerCase(), path);
        }
      }
    }
  }

  final Set<String> _paths = {};
  final Map<String, Set<String>> _foldedPaths = {};
  final Map<String, Set<String>> _names = {};

  void _add(Map<String, Set<String>> map, String key, String path) =>
      map.putIfAbsent(key, () => <String>{}).add(path);

  void _addDocument(String path) {
    if (!_paths.add(path)) return;
    _add(_foldedPaths, path.toLowerCase(), path);
    _add(_names, _basename(path).toLowerCase(), path);
    _add(_names, _withoutNoteExtension(_basename(path)).toLowerCase(), path);
  }

  static String? _normalPath(String input) {
    final parts = <String>[];
    for (final part in input.split('/')) {
      if (part.isEmpty || part == '.') continue;
      if (part == '..') {
        if (parts.isEmpty) return null;
        parts.removeLast();
      } else {
        parts.add(part);
      }
    }
    return parts.join('/');
  }

  VaultLinkLookup? _exact(String candidate) {
    // An extension-free note path is normally a Markdown path. An actual
    // file with that exact spelling wins first.
    final alternatives = <String>[candidate];
    if (!candidate.toLowerCase().endsWith('.md') &&
        !candidate.toLowerCase().endsWith('.base')) {
      alternatives.add('$candidate.md');
      alternatives.add('$candidate.base');
    }
    for (final path in alternatives) {
      if (_paths.contains(path)) {
        return VaultLinkLookup(VaultLinkState.resolved, path: path);
      }
    }
    for (final path in alternatives) {
      final values = _foldedPaths[path.toLowerCase()];
      if (values == null || values.isEmpty) continue;
      if (values.length == 1) {
        return VaultLinkLookup(VaultLinkState.resolved, path: values.single);
      }
      return const VaultLinkLookup(VaultLinkState.ambiguous);
    }
    return null;
  }

  VaultLinkLookup resolve(String target, {required String fromPath}) {
    final clean = target.split('#').first.trim().replaceAll('\\', '/');
    if (clean.isEmpty) {
      return _exact(fromPath) ?? const VaultLinkLookup(VaultLinkState.ignored);
    }
    if (clean.contains('://') || clean.contains('\u0000') ||
        clean.startsWith('//') || RegExp(r'^[a-zA-Z]+:').hasMatch(clean)) {
      return const VaultLinkLookup(VaultLinkState.ignored);
    }
    final slash = fromPath.lastIndexOf('/');
    final folder = slash < 0 ? '' : fromPath.substring(0, slash);
    final root = _normalPath(clean);
    final relative = _normalPath(folder.isEmpty ? clean : '$folder/$clean');
    // Paths containing a slash are explicit (root-first; relative only if
    // no exact target). Bare names prefer the source folder.
    final candidates = clean.startsWith('/')
        ? [root]
        : clean.contains('/')
        ? (clean.startsWith('./') || clean.startsWith('../')
            ? [relative] : [root, relative])
        : [relative, root];
    for (final candidate in candidates.whereType<String>()) {
      if (candidate.isEmpty) continue;
      final found = _exact(candidate);
      if (found != null) return found;
    }
    if (clean.contains('/')) {
      return const VaultLinkLookup(VaultLinkState.missing);
    }
    final names = _names[clean.toLowerCase()] ?? const <String>{};
    if (names.length == 1) {
      return VaultLinkLookup(VaultLinkState.resolved, path: names.single);
    }
    return VaultLinkLookup(names.isEmpty ? VaultLinkState.missing : VaultLinkState.ambiguous);
  }
}

class WorkspaceHit {
  const WorkspaceHit(this.note, this.score, this.context);
  final ParsedNote note;
  final int score;
  final String context;
}

class _SearchEntry {
  _SearchEntry(this.note)
    : title = _fold(note.title),
      aliases = note.aliases.map(_fold).join(' '),
      path = _fold(note.document.path),
      tags = note.tags.map((e) => _fold(e).replaceFirst('#', '')).toSet();
  final ParsedNote note;
  final String title, aliases, path;
  final Set<String> tags;
}

enum WorkspaceIssueKind { missingLink, ambiguousLink, duplicateName }

class WorkspaceIssue {
  const WorkspaceIssue(this.kind, this.sourcePath, this.target);
  final WorkspaceIssueKind kind;
  final String sourcePath, target;
}

class WorkspaceDiagnostics {
  const WorkspaceDiagnostics({
    required this.notes, required this.localAttachments,
    required this.remoteAttachments, required this.issues,
    required this.totalIssues,
  });
  final int notes, localAttachments, remoteAttachments, totalIssues;
  final List<WorkspaceIssue> issues;
}

class WorkspaceNavigation {
  WorkspaceNavigation(Iterable<ParsedNote> notes, Iterable<VaultDocument> documents)
    : _notes = notes.where(workspaceNoteVisible).toList(growable: false),
      _documents = documents.where((d) => workspaceVisiblePath(d.path)).toList(growable: false),
      _catalog = VaultLinkCatalog(notes, documents);
  final List<ParsedNote> _notes;
  final List<VaultDocument> _documents;
  final VaultLinkCatalog _catalog;
  late final List<_SearchEntry> _search = _notes.map(_SearchEntry.new).toList(growable: false);
  late final Map<String,ParsedNote> _notesByPath={for(final note in _notes)note.document.path:note};
  final _bodyCache=<String,String>{};
  var _cachedChars=0;
  static const _cacheLimit=2*1024*1024;

  ParsedNote? noteAt(String path)=>_notesByPath[path];

  String _normalizedBody(_SearchEntry entry){
    final path=entry.note.document.path;
    final cached=_bodyCache.remove(path);
    if(cached!=null){
      _bodyCache[path]=cached;
      return cached;
    }
    // Normalize only on a body match and never truncate the searchable text.
    final text=_fold(markdownWithoutFenceContent(entry.note.body));
    if(text.length<=256*1024){
      while(_bodyCache.isNotEmpty&&_cachedChars+text.length>_cacheLimit){
        _cachedChars-=_bodyCache.remove(_bodyCache.keys.first)!.length;
      }
      _bodyCache[path]=text;_cachedChars+=text.length;
    }
    return text;
  }

  List<WorkspaceHit> search(String query, {int limit = 50}) {
    final terms = _fold(query.trim()).split(RegExp(r'\s+'))
        .where((part) => part.isNotEmpty).take(12).toList();
    if (terms.isEmpty || limit <= 0) return [];
    final hits = <WorkspaceHit>[];
    for (final entry in _search) {
      var score = 0;
      var accepted = true;
      String context = '';
      String? normalizedBody;
      for (final term in terms) {
        if (term.startsWith('#')) {
          final tag = term.substring(1);
          if (!entry.tags.any((t) => t == tag || t.startsWith('$tag/'))) {
            accepted = false;
            break;
          }
          score += 60;
        } else if (term.startsWith('path:')) {
          if (!entry.path.contains(term.substring(5))) {
            accepted = false;
            break;
          }
          score += 40;
        } else if (entry.title == term) {
          score += 200;
        } else if (entry.title.startsWith(term)) {
          score += 120;
        } else if (entry.title.contains(term)) {
          score += 90;
        } else if (entry.aliases.contains(term)) {
          score += 75;
        } else if (entry.tags.any((tag) => tag.contains(term))) {
          score += 55;
        } else if (entry.path.contains(term)) {
          score += 35;
        } else {
          final body=normalizedBody??=_normalizedBody(entry);
          final at = body.indexOf(term);
          if (at < 0) {
            accepted = false;
            break;
          }
          score += 10;
          if (context.isEmpty) {
            // Search context is bounded and shown only on this device.
            final start = (at - 28).clamp(0, body.length);
            final end = (at + term.length + 66).clamp(0, body.length);
            context = body.substring(start, end)
                .replaceAll(RegExp(r'\s+'), ' ').trim();
          }
        }
      }
      if (accepted) hits.add(WorkspaceHit(entry.note, score, context));
    }
    hits.sort((a, b) {
      final byScore = b.score.compareTo(a.score);
      return byScore != 0 ? byScore :
        a.note.document.path.compareTo(b.note.document.path);
    });
    return hits.take(limit.clamp(1, 100)).toList(growable: false);
  }

  WorkspaceDiagnostics diagnostics({int limit = 1000}) {
    final issues = <WorkspaceIssue>[];
    var total = 0;
    void add(WorkspaceIssue issue) {
      total++;
      if (issues.length < limit) issues.add(issue);
    }
    for (final note in _notes) {
      final seen = <String>{};
      for (final link in note.links) {
        if (!seen.add(link.target)) continue;
        final found = _catalog.resolve(link.target, fromPath: note.document.path);
        if (found.state == VaultLinkState.missing) {
          add(WorkspaceIssue(WorkspaceIssueKind.missingLink,
              note.document.path, link.target));
        } else if (found.state == VaultLinkState.ambiguous) {
          add(WorkspaceIssue(WorkspaceIssueKind.ambiguousLink,
              note.document.path, link.target));
        }
      }
    }
    final groups = <String, List<ParsedNote>>{};
    for (final note in _notes) {
      groups.putIfAbsent(_basename(note.document.path).toLowerCase(), () => [])
          .add(note);
    }
    for (final group in groups.entries.where((e) => e.value.length > 1)) {
      for (final note in group.value) {
        add(WorkspaceIssue(WorkspaceIssueKind.duplicateName,
            note.document.path, group.key));
      }
    }
    final attachments = _documents.where((d) => !d.isMarkdown && !d.isBase);
    return WorkspaceDiagnostics(
      notes: _notes.length,
      localAttachments: attachments.where((d) => !d.remoteOnly).length,
      remoteAttachments: attachments.where((d) => d.remoteOnly).length,
      issues: List.unmodifiable(issues),
      totalIssues: total,
    );
  }
}

/// Explicit encrypted profile-local note favorites, never vault Markdown.
class WorkspacePins {
  WorkspacePins(Iterable<String> paths)
    : paths = List.unmodifiable(paths.where(_valid).toSet().take(100));
  final List<String> paths;
  static bool _valid(String path) =>
      workspaceVisiblePath(path) && path.length <= 2048 &&
      (path.toLowerCase().endsWith('.md') || path.toLowerCase().endsWith('.base'));

  WorkspacePins toggle(String path) {
    if (!_valid(path)) return this;
    if (paths.contains(path)) {
      return WorkspacePins(paths.where((p) => p != path));
    }
    return WorkspacePins([path, ...paths]);
  }

  Uint8List encode() => Uint8List.fromList(utf8.encode(jsonEncode(paths)));
  static WorkspacePins decode(Uint8List? bytes) {
    if (bytes == null || bytes.length > 220000) return WorkspacePins([]);
    try {
      final values = jsonDecode(utf8.decode(bytes));
      return values is List ? WorkspacePins(values.whereType<String>()) : WorkspacePins([]);
    } catch (_) {
      return WorkspacePins([]);
    }
  }
}

/// Full vault-relative Obsidian link. Keep unambiguous directory names and
/// avoid generating a broken link for paths containing wiki syntax.
String? workspaceWikiLink(String path) {
  if(path.isEmpty||path.startsWith('/')||path.contains('\\')||
      RegExp(r'[\[\]|#\x00-\x1f]').hasMatch(path)||
      path.split('/').any((part)=>part.isEmpty||part=='.'||part=='..')) {
    return null;
  }
  final target=path.replaceFirst(RegExp(r'\.md$',caseSensitive:false),'');
  return target.isEmpty?null:'[[$target]]';
}
