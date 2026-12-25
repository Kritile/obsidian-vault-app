import '../markdown/obsidian_parser.dart';
import '../markdown/work_entry_codec.dart';
import 'vault_models.dart';
import 'project_workspace.dart';
import 'markdown_fences.dart';
import 'workspace_navigation.dart';
import '../../shared/app_log.dart';

class VaultIndex {
  VaultIndex(this._parser, this._workCodec);
  final ObsidianParser _parser;
  final WorkEntryCodec _workCodec;
  final List<ParsedNote> notes = [];
  final List<VaultDocument> documents = [];
  int _revision=0;
  int get revision=>_revision;
  final Map<String, ParsedNote> _notesByPath = {};
  VaultLinkCatalog _linkCatalog = VaultLinkCatalog([], []);
  final _searchByPath=<String,_VaultSearchEntry>{};
  final _bodyCache=<String,({ParsedNote note,String text})>{};
  int _cachedBodyChars=0;
  static const _maxCachedBodyChars=2*1024*1024;
  Map<String,List<ParsedNote>>? _backlinks;

  void rebuild(Iterable<VaultDocument> documents) {
    // Materialize before clearing: callers may pass the current document list.
    final snapshot=List<VaultDocument>.of(documents);
    final previous = {for (final note in notes) note.document.path: note};
    final previousSearch=Map<String,_VaultSearchEntry>.of(_searchByPath);
    this.documents
      ..clear()
      ..addAll(snapshot);
    notes
      ..clear()
      ..addAll(
        snapshot.where((file) => file.isMarkdown || file.isBase).map((file) {
          final prior = previous[file.path];
          if (prior != null && identical(prior.document, file)) return prior;
          return _parser.parse(file);
        }),
      );
    this.documents.sort((a, b) => a.path.compareTo(b.path));
    notes.sort((a, b) => a.document.path.compareTo(b.document.path));
    _notesByPath
      ..clear()
      ..addEntries(notes.map((note) => MapEntry(note.document.path, note)));
    _linkCatalog = VaultLinkCatalog(notes, this.documents);
    _revision++;
    _backlinks=null;
    _searchByPath.clear();
    for(final note in notes){
      final old=previousSearch[note.document.path];
      _searchByPath[note.document.path]=old!=null&&identical(old.note,note)?old:_VaultSearchEntry(note);
    }
    _bodyCache.removeWhere((path,entry){
      if(identical(_notesByPath[path],entry.note))return false;
      _cachedBodyChars-=entry.text.length;return true;
    });
    AppLog.info(
      'Index',
      'Индекс перестроен: ${this.documents.length} файлов, ${notes.length} заметок/баз',
    );
  }

  List<ParsedNote> search(String query) {
    final normalized=_foldSearch(query.trim());
    if(normalized.isEmpty)return List.unmodifiable(notes);
    return notes.where((note){
      final entry=_searchByPath[note.document.path]??_VaultSearchEntry(note);
      return entry.matches(normalized)||_normalizedBody(note).contains(normalized);
    }).toList(growable:false);
  }

  /// Bound the lowercase text cache rather than keeping a second copy of an
  /// arbitrarily large vault in memory. Long documents still search in full.
  String _normalizedBody(ParsedNote note){
    final path=note.document.path;
    final cached=_bodyCache.remove(path);
    if(cached!=null){
      _cachedBodyChars-=cached.text.length;
      if(identical(cached.note,note)){
        _bodyCache[path]=cached;_cachedBodyChars+=cached.text.length;
        return cached.text;
      }
    }
    final text=_foldSearch(note.body);
    if(text.length<=256*1024){
      while(_bodyCache.isNotEmpty&&_cachedBodyChars+text.length>_maxCachedBodyChars){
        final discarded=_bodyCache.remove(_bodyCache.keys.first)!;
        _cachedBodyChars-=discarded.text.length;
      }
      _bodyCache[path]=(note:note,text:text);
      _cachedBodyChars+=text.length;
    }
    return text;
  }

  List<VaultDocument> searchFiles(String query) {
    final normalized = _foldSearch(query.trim());
    return documents
        .where((file) => !file.isMarkdown && !file.isBase)
        .where((file) => !file.path.startsWith('.pavel-vault/'))
        .where(
          (file) =>
              normalized.isEmpty ||
              _foldSearch(file.path).contains(normalized),
        )
        .toList(growable: false);
  }

  List<ParsedNote> get projects => notes
      .where((note) => note.type == VaultEntityType.project)
      .toList(growable: false);
  List<ParsedNote> get tasks => notes
      .where((note) => note.type == VaultEntityType.task)
      .toList(growable: false);
  List<ParsedNote> get projectNotes => notes
      .where((note) => note.type == VaultEntityType.projectNote)
      .toList(growable: false);
  List<ParsedNote> get trainings => notes
      .where((note) => note.type == VaultEntityType.training)
      .toList(growable: false);
  List<ParsedNote> get dailies => notes
      .where((note) => note.type == VaultEntityType.daily)
      .toList(growable: false);

  List<WorkEntry> workEntries(ReportPeriod period) {
    final result = <WorkEntry>[];
    for (final note in notes.where(
      (note) => note.type == VaultEntityType.daily,
    )) {
      final date = note.date;
      if (date == null ||
          date.isBefore(period.start) ||
          date.isAfter(period.end)) {
        continue;
      }
      final section = _section(note.body, 'Что было сделано');
      for (final line
          in section
              .split('\n')
              .where((line) => line.trimLeft().startsWith('-'))) {
        final entry = _workCodec.parse(
          line,
          path: note.document.path,
          date: date,
        );
        if (entry != null) result.add(entry);
      }
    }
    result.sort((a, b) => b.date.compareTo(a.date));
    return result;
  }

  ProjectWorkspace projectWorkspace(String path){
    final project=byPath(path);
    if(project==null||project.type!=VaultEntityType.project){
      return ProjectWorkspace(project:null,name:'');
    }
    final name=ProjectWorkspace.nameOf(project);
    final ambiguous=name.trim().isEmpty||
        projects.where((note)=>ProjectWorkspace.nameOf(note)==name).length!=1;
    return ProjectWorkspace(project:project,name:name,ambiguous:ambiguous,
      tasks:ambiguous?const []:tasks.where((note)=>note.frontmatter['project']==name),
      materials:ambiguous?const []:projectNotes.where((note)=>note.frontmatter['project']==name));
  }

  ParsedNote? byPath(String path) => _notesByPath[path];

  VaultLinkLookup resolveTarget(String target,{required String fromPath})=>
      _linkCatalog.resolve(target,fromPath:fromPath);

  VaultDocument? documentAt(String path)=>documents.where((document)=>document.path==path).firstOrNull;

  ParsedNote? resolveLink(String target, {required String fromPath}) {
    final resolved = resolveTarget(target, fromPath: fromPath);
    return resolved.path == null ? null : byPath(resolved.path!);
  }

  List<ParsedNote> backlinks(ParsedNote target){
    final reverse=_backlinks??=_buildBacklinks();
    return List.unmodifiable(reverse[target.document.path]??const <ParsedNote>[]);
  }

  Map<String,List<ParsedNote>> _buildBacklinks(){
    final reverse=<String,List<ParsedNote>>{};
    for(final note in notes){
      final destinations=<String>{};
      for(final link in note.links){
        final found=_linkCatalog.resolve(link.target,fromPath:note.document.path).path;
        if(found==null||found==note.document.path||!_notesByPath.containsKey(found)||!destinations.add(found))continue;
        reverse.putIfAbsent(found,()=>[]).add(note);
      }
    }
    return reverse;
  }

  List<ParsedNote> related(ParsedNote target, {int limit = 12}) {
    final incoming = backlinks(
      target,
    ).map((note) => note.document.path).toSet();
    final outgoing = target.links
        .map((link) => resolveLink(link.target, fromPath: target.document.path))
        .whereType<ParsedNote>()
        .map((note) => note.document.path)
        .toSet();
    final values =
        notes
            .where((note) => note.document.path != target.document.path)
            .map((note) {
              final direct =
                  incoming.contains(note.document.path) ||
                  outgoing.contains(note.document.path);
              final sharedTags = note.tags
                  .toSet()
                  .intersection(target.tags.toSet())
                  .length;
              final sameProject =
                  note.frontmatter['project'] != null &&
                  note.frontmatter['project'] == target.frontmatter['project'];
              return (
                note: note,
                score:
                    (direct ? 1000 : 0) +
                    (sameProject ? 100 : 0) +
                    sharedTags * 10,
              );
            })
            .where((item) => item.score > 0)
            .toList()
          ..sort((a, b) {
            final score = b.score.compareTo(a.score);
            return score != 0 ? score : a.note.title.compareTo(b.note.title);
          });
    return values.take(limit).map((item) => item.note).toList(growable: false);
  }

  String _section(String body,String name) {
    final semantic=markdownWithoutFenceContent(body);
    final headings=RegExp(r'^ {0,3}#{1,6}[ \t]+(.+)$',multiLine:true);
    for(final heading in headings.allMatches(semantic)){
      final label=heading[1]!.trim().replaceFirst(RegExp(r'[ \t]+#+$'),'').trimRight();
      if(label.toLowerCase()==name.toLowerCase()){
        return _parser.readSection(semantic,label);
      }
    }
    return '';
  }
}

String _foldSearch(String value)=>value.toLowerCase().replaceAll('ё','е');

class _VaultSearchEntry{
  _VaultSearchEntry(this.note):
    title=_foldSearch(note.title),path=_foldSearch(note.document.path),
    tags=note.tags.map(_foldSearch).toList(growable:false),
    aliases=note.aliases.map(_foldSearch).toList(growable:false);
  final ParsedNote note;
  final String title,path;
  final List<String> tags,aliases;
  bool matches(String query)=>title.contains(query)||path.contains(query)||
    tags.any((tag)=>tag.contains(query))||aliases.any((alias)=>alias.contains(query));
}
