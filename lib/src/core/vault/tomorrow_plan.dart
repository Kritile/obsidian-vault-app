import '../markdown/markdown_outline.dart';
import 'markdown_fences.dart';

const tomorrowHeading='Что нужно сделать завтра';

class TomorrowPlanSection {
  const TomorrowPlanSection({required this.exists,this.problem,this.start=0,this.end=0,
    this.level=3,this.heading='',this.raw='',this.newline='\n'});
  final bool exists;
  final String? problem;
  final int start,end,level;
  final String heading,raw,newline;
  String get text=>normalizeTomorrowBody(raw);
  bool sameRevision(TomorrowPlanSection other)=>exists==other.exists&&heading==other.heading&&raw==other.raw&&level==other.level;
}

/// Trim only surrounding blank lines; keep spaces in content and normalize
/// the editor representation of newline sequences to LF.
String normalizeTomorrowBody(String input){
  final value=input.replaceAll('\r\n','\n').replaceAll('\r','\n');
  if(value.trim().isEmpty)return '';
  return value.replaceFirst(RegExp(r'^(?:[ \t]*\n)+'),'')
      .replaceFirst(RegExp(r'(?:\n[ \t]*)+$'),'');
}

/// Find an actual unique ATX heading, including its nested subheadings, and
/// preserve UTF-16 offsets so the rest of the document stays untouched.
TomorrowPlanSection tomorrowPlanSection(String source){
  final newline=source.contains('\r\n')?'\r\n':'\n';
  final outline=markdownOutline(source);
  final matches=outline.where((heading)=>heading.title.toLowerCase()==tomorrowHeading.toLowerCase()).toList();
  if(matches.isEmpty)return TomorrowPlanSection(exists:false,newline:newline);
  if(matches.length!=1)return const TomorrowPlanSection(exists:true,problem:'Несколько разделов с одинаковым заголовком');
  final h=matches.single;
  final line=RegExp(r'[^\r\n]*(?:\r\n|\n|\r|$)').matchAsPrefix(source,h.offset);
  final heading=line?.group(0)??'';
  if(!RegExp(r'^ {0,3}#{1,6}[ \t]+').hasMatch(heading)){
    return const TomorrowPlanSection(exists:true,problem:'Нестандартный заголовок; откройте исходную заметку');
  }
  final start=line!.end;
  final end=outline.where((heading)=>heading.offset>h.offset&&heading.level<=h.level).firstOrNull?.offset??source.length;
  final eol=heading.endsWith('\r\n')?'\r\n':heading.endsWith('\n')?'\n':heading.endsWith('\r')?'\r':newline;
  return TomorrowPlanSection(exists:true,start:start,end:end,level:h.level,
      heading:heading,raw:source.substring(start,end),newline:eol);
}

String? tomorrowBodyError(String body,int level){
  if(markdownFences(body).any((fence)=>!fence.closed))return 'Закройте блок кода';
  // Prefix a real heading so leading --- in the editable body is not
  // mistaken for YAML frontmatter by the outline parser.
  if(markdownOutline('# Vellum\n\n$body').skip(1).any((h)=>h.level<=level)){
    return 'Используйте только подзаголовки внутри раздела';
  }
  return null;
}

String writeTomorrowPlan(String source,TomorrowPlanSection section,String body){
  if(section.problem!=null)throw StateError(section.problem!);
  final normalized=normalizeTomorrowBody(body);
  final error=tomorrowBodyError(normalized,section.level);
  if(error!=null)throw ArgumentError(error);
  if(normalized==section.text)return source;
  final eol=section.newline;
  final value=normalized.replaceAll('\n',eol);
  if(!section.exists){
    if(markdownFences(source).any((fence)=>!fence.closed)){
      throw StateError('Невозможно добавить раздел внутри незакрытого блока кода');
    }
    final separator=source.isEmpty?'':source.endsWith('$eol$eol')?'':source.endsWith(eol)?eol:'$eol$eol';
    return '$source${separator}### $tomorrowHeading$eol$eol$value$eol';
  }
  final terminated=section.heading.endsWith('\n')||section.heading.endsWith('\r');
  final prefix=terminated?'':eol;
  final replacement=value.isEmpty?'$prefix$eol':'$prefix$eol$value$eol${section.end<source.length?eol:''}';
  return source.replaceRange(section.start,section.end,replacement);
}
