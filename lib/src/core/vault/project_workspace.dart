import 'vault_models.dart';

/// Read-only, exact-metadata scope. A name collision is deliberately not
/// resolved using a guessed directory or basename.
final class ProjectWorkspace {
  ProjectWorkspace({required this.project,required this.name,
    this.ambiguous=false,Iterable<ParsedNote> tasks=const [],Iterable<ParsedNote> materials=const []})
      :tasks=List.unmodifiable(tasks),materials=List.unmodifiable(materials);
  final ParsedNote? project;
  final String name;
  final bool ambiguous;
  final List<ParsedNote> tasks,materials;

  bool get archived=>project!=null&&(project!.frontmatter['archived']==true||
      project!.frontmatter['status']=='archived'||project!.document.path.startsWith('Archive/'));
  bool get canCreate=>project!=null&&!ambiguous&&!archived&&name.isNotEmpty&&
      !project!.document.metadataOnly&&!project!.document.remoteOnly;
  static String nameOf(ParsedNote note)=>note.frontmatter['project']?.toString()??note.title;
  static bool complete(ParsedNote note)=>note.frontmatter['complete']==true||note.frontmatter['status']=='done';
  int get completedCount=>tasks.where(complete).length;

  List<ParsedNote> filteredTasks(String query,{String filter='all'}) =>
      tasks.where((note)=>_matches(note,query)&&(switch(filter){
        'open'=>!complete(note),'done'=>complete(note),_=>true,
      })).toList(growable:false)..sort((a,b){
        if(complete(a)!=complete(b))return complete(a)?1:-1;
        return _recent(a,b);
      });
  List<ParsedNote> filteredMaterials(String query)=>materials.where((note)=>_matches(note,query))
      .toList(growable:false)..sort(_recent);

  static int _recent(ParsedNote a,ParsedNote b){
    final time=b.document.modifiedAt.compareTo(a.document.modifiedAt);
    return time==0?a.document.path.compareTo(b.document.path):time;
  }
  static String _fold(String value)=>value.toLowerCase().replaceAll('ё','е');
  static bool _matches(ParsedNote note,String query){
    final value=query.trim();
    if(value.isEmpty)return true;
    final text=_fold('${note.title}\n${note.document.path}\n${note.aliases.join(' ')}\n${note.tags.join(' ')}\n${note.body}');
    return _fold(value).split(RegExp(r'\s+')).every(text.contains);
  }
}
