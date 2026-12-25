import '../vault/markdown_fences.dart';

class MarkdownHeading {
  const MarkdownHeading({required this.level,required this.title,required this.offset,required this.line});
  final int level,offset,line;
  final String title;
}

final _lines=RegExp(r'[^\r\n]*(?:\r\n|\n|\r|$)');
String _lineText(String value)=>value.replaceFirst(RegExp(r'[\r\n]+$'),'');
String _mask(String value)=>value.replaceAll(RegExp(r'[^\r\n]'),' ');

/// A source outline of ordinary ATX and Setext headings. Ignore frontmatter,
/// literal fenced code and standalone comment blocks without altering offsets.
/// Offsets are UTF-16 indices, suitable for TextEditingController selection.
List<MarkdownHeading> markdownOutline(String source){
  var bodyStart=0;
  final opening=RegExp(r'^---(?:\r\n|\n|\r)').firstMatch(source);
  if(opening!=null){
    for(final line in _lines.allMatches(source,opening.end)){
      if(_lineText(line.group(0)!)=='---'){bodyStart=line.end;break;}
    }
    if(bodyStart==0)return const [];
  }
  var masked=markdownWithoutFenceContent(source.substring(bodyStart));
  masked=masked.replaceAllMapped(RegExp(r'^ {0,3}<!--[\s\S]*?(?:-->|(?![\s\S]))',multiLine:true),(m)=>_mask(m.group(0)!));
  masked=masked.replaceAllMapped(RegExp(r'^ {0,3}%%[\s\S]*?(?:%%|(?![\s\S]))',multiLine:true),(m)=>_mask(m.group(0)!));
  final atx=RegExp(r'^ {0,3}(#{1,6})(?:[ \t]+(.*)|[ \t]*$)');
  final setext=RegExp(r'^ {0,3}(=+|-+)[ \t]*$');
  final block=RegExp(r'^(?: {4}|\t| {0,3}(?:>|[-+*][ \t]+|[0-9]+[.)][ \t]+|<|\||\[[^\]]+\]:))');
  final rule=RegExp(r'^ {0,3}(?:[-*_][ \t]*){3,}$');
  final result=<MarkdownHeading>[];
  final paragraph=<({String text,int offset,int line})>[];
  var paragraphAllowed=true;
  var lineNumber=RegExp(r'\r\n|\n|\r').allMatches(source.substring(0,bodyStart)).length+1;
  for(final match in _lines.allMatches(masked)){
    if(match.start==match.end)continue;
    final line=_lineText(match.group(0)!);
    final number=lineNumber++;
    final heading=atx.firstMatch(line);
    if(heading!=null){
      paragraph.clear();paragraphAllowed=true;
      final title=(heading.group(2)??'').replaceFirst(RegExp(r'[ \t]+#+[ \t]*$'),'').trim();
      if(title.isNotEmpty&&!RegExp(r'^#+$').hasMatch(title)){
        result.add(MarkdownHeading(level:heading.group(1)!.length,title:title,
          offset:bodyStart+match.start,line:number));
      }
      continue;
    }
    final underline=setext.firstMatch(line);
    if(underline!=null&&paragraph.isNotEmpty){
      result.add(MarkdownHeading(level:underline.group(1)!.startsWith('=')?1:2,
        title:paragraph.map((part)=>part.text).join(' '),
        offset:paragraph.first.offset,line:paragraph.first.line));
      paragraph.clear();paragraphAllowed=true;continue;
    }
    if(line.trim().isEmpty){
      paragraph.clear();paragraphAllowed=true;continue;
    }
    if(block.hasMatch(line)||rule.hasMatch(line)||underline!=null){
      paragraph.clear();paragraphAllowed=false;continue;
    }
    if(paragraphAllowed){
      paragraph.add((text:line.trim(),offset:bodyStart+match.start,line:number));
    }
  }
  return List.unmodifiable(result);
}
