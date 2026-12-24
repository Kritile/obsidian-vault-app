import 'package:flutter/services.dart';

enum MarkdownEditAction {bold,italic,inlineCode,wikiLink,heading,bullet,checkbox,quote,codeBlock}

TextEditingValue applyMarkdownEdit(TextEditingValue value,MarkdownEditAction action) {
  final text=value.text;
  final selection=value.selection;
  final start=selection.isValid?selection.start.clamp(0,text.length):text.length;
  final end=selection.isValid?selection.end.clamp(start,text.length):start;
  return switch(action){
    MarkdownEditAction.bold=>_wrap(value,start,end,'**','**'),
    MarkdownEditAction.italic=>_wrap(value,start,end,'*','*'),
    MarkdownEditAction.inlineCode=>_wrap(value,start,end,'`','`'),
    MarkdownEditAction.wikiLink=>_wrap(value,start,end,'[[',']]'),
    MarkdownEditAction.codeBlock=>_wrap(value,start,end,'```\n','\n```'),
    MarkdownEditAction.heading=>_linePrefix(value,start,end,'## '),
    MarkdownEditAction.bullet=>_linePrefix(value,start,end,'- '),
    MarkdownEditAction.checkbox=>_linePrefix(value,start,end,'- [ ] '),
    MarkdownEditAction.quote=>_linePrefix(value,start,end,'> '),
  };
}

TextEditingValue _result(String text,int start,int end) => TextEditingValue(
  text:text,selection:TextSelection(baseOffset:start,extentOffset:end),
  composing:TextRange.empty,
);

TextEditingValue _wrap(TextEditingValue value,int start,int end,String prefix,String suffix){
  final text=value.text;
  final selected=text.substring(start,end);
  // Toggle surrounding markers off only when a nonempty selection is between
  // the exact delimiters; caret insertion leaves two markers and an editable gap.
  var allowUnwrap=true;
  if(prefix=='*'&&suffix=='*'){
    var left=0,right=0;
    for(var i=start-1;i>=0&&text[i]=='*';i--){left++;}
    for(var i=end;i<text.length&&text[i]=='*';i++){right++;}
    allowUnwrap=left.isOdd&&right.isOdd;
  }
  if(allowUnwrap&&start<end&&start>=prefix.length&&end+suffix.length<=text.length&&
      text.substring(start-prefix.length,start)==prefix&&
      text.substring(end,end+suffix.length)==suffix){
    final next=text.replaceRange(start-prefix.length,end+suffix.length,selected);
    return _result(next,start-prefix.length,end-prefix.length);
  }
  final next=text.replaceRange(start,end,'$prefix$selected$suffix');
  return _result(next,start+prefix.length,end+prefix.length);
}

TextEditingValue _linePrefix(TextEditingValue value,int start,int end,String prefix){
  final text=value.text;
  final first=start==0?0:text.lastIndexOf('\n',start-1)+1;
  final lastOffset=end>start?end-1:end;
  final nextNewline=text.indexOf('\n',lastOffset);
  final last=nextNewline<0?text.length:nextNewline;
  final lines=text.substring(first,last).split('\n');
  bool marked(String line)=>prefix=='- [ ] '
    ? line.startsWith('- [ ] ')||line.startsWith('- [x] ')||line.startsWith('- [X] ')
    : line.startsWith(prefix);
  final remove=lines.every(marked);
  final nextLines=lines.map((line){
    if(remove)return line.substring(prefix.length);
    if(marked(line))return line;
    if(prefix=='## '){
      return '$prefix${line.replaceFirst(RegExp(r'^#{1,6} '),'')}';
    }
    return '$prefix$line';
  }).toList();
  final replacement=nextLines.join('\n');
  final updated=text.replaceRange(first,last,replacement);
  if(start==end){
    final delta=nextLines.first.length-lines.first.length;
    final offset=(start+delta).clamp(first,first+replacement.length);
    return _result(updated,offset,offset);
  }
  return _result(updated,first,first+replacement.length);
}
