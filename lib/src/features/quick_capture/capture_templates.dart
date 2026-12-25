import '../../core/markdown/markdown_fences.dart';
import '../../core/markdown/obsidian_parser.dart';
import '../../core/vault/life_hub.dart';
import '../../core/vault/vault_models.dart';
import '../../core/vault/workspace_navigation.dart';
import 'capture_model.dart';

class QuickTemplateChoice {
  const QuickTemplateChoice({required this.path,required this.name,
    required this.source,this.body='',this.problem});
  final String path,name,source,body;
  final String? problem;
  bool get available=>problem==null;
}

/// These are static body snippets, not Obsidian/Templater programs.
/// No frontmatter is imported, no dynamic code is evaluated.
List<QuickTemplateChoice> quickTemplateChoices(Iterable<ParsedNote> notes,{
  required String title,required DateTime at,
}){
  final candidates=notes.where((note)=>note.document.isMarkdown&&
    note.document.path.toLowerCase().startsWith('templates/')&&workspaceNoteVisible(note)).toList();
  final paths=<String,int>{};
  for(final note in candidates){
    paths.update(note.document.path.toLowerCase(),(count)=>count+1,ifAbsent:()=>1);
  }
  final result=<QuickTemplateChoice>[];
  for(final note in candidates){
    final path=note.document.path;
    final name=path.split('/').last.replaceFirst(RegExp(r'\.md$',caseSensitive:false),'');
    final source=note.document.text;
    QuickTemplateChoice unavailable(String why)=>QuickTemplateChoice(path:path,name:name,source:source,problem:why);
    if(paths[path.toLowerCase()]!=1){result.add(unavailable('Неоднозначный путь шаблона'));continue;}
    if(source.length>131072){result.add(unavailable('Слишком большой шаблон'));continue;}
    try{
      var body=ObsidianParser().validate(note.document).body.trim();
      if(RegExp(r'<%|%>|<\s*[!/?a-z]|javascript\s*:|!\[\[|\x60+\s*\$?=',caseSensitive:false).hasMatch(body)||
          markdownFences(body).isNotEmpty){
        result.add(unavailable('Динамический шаблон или код: автоматическая вставка недоступна'));
        continue;
      }
      final fields=RegExp(r'\{\{([^{}]+)\}\}');
      final keys=fields.allMatches(body).map((match)=>match.group(1)!.trim().toLowerCase()).toList();
      final remainder=body.replaceAll(fields,'');
      const supported={'title','date','time'};
      if(remainder.contains('{{')||remainder.contains('}}')||keys.any((key)=>!supported.contains(key))){
        result.add(unavailable('Неподдерживаемые параметры шаблона'));continue;
      }
      final heading=normalizeCaptureTitle(title);
      if(heading.isEmpty&&keys.contains('title')){result.add(unavailable('Сначала укажите название заметки'));continue;}
      // QuickNoteDraft already creates the note's H1.
      body=body.replaceFirst(RegExp(r'^# [ \t]*\{\{[ \t]*title[ \t]*\}\}[ \t]*(?:\r?\n|$)',caseSensitive:false),'').trim();
      final escaped=heading.replaceAllMapped(RegExp(r'[\\\x60*_{}\[\]<>#!|~]'),(m)=>'\\${m[0]}');
      final values={
        'title':escaped,
        'date':lifeDay(at),
        'time':'${at.hour.toString().padLeft(2,'0')}:${at.minute.toString().padLeft(2,'0')}',
      };
      body=body.replaceAllMapped(fields,(match)=>values[match.group(1)!.trim().toLowerCase()]!);
      if(body.trim().isEmpty){result.add(unavailable('Нет текста для вставки'));continue;}
      result.add(QuickTemplateChoice(path:path,name:name,source:source,body:body));
    }on FormatException{
      result.add(unavailable('Некорректный Markdown или YAML'));
    }
  }
  result.sort((a,b)=>a.path.toLowerCase().compareTo(b.path.toLowerCase()));
  return List.unmodifiable(result);
}

String appendQuickTemplate(String draft,String body){
  if(draft.isEmpty)return body;
  final separator=draft.endsWith('\n\n')?'':draft.endsWith('\n')?'\n':'\n\n';
  return '$draft$separator$body';
}
