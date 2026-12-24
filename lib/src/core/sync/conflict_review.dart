import 'dart:convert';

import 'sync_models.dart';
import '../vault/life_hub.dart';

class ConflictReview {
  const ConflictReview({required this.textEditable, this.localText, this.remoteText, this.baseText, this.suggestedText});
  final bool textEditable;
  final String? localText, remoteText, baseText, suggestedText;
}

ConflictReview inspectConflict(SyncConflict conflict) {
  if (conflict.localMissing || conflict.remoteMissing) {
    return const ConflictReview(textEditable: false);
  }
  final lower = conflict.path.toLowerCase();
  const extensions = ['.md','.base','.txt','.csv','.tsv','.json','.yaml','.yml',
    '.xml','.svg','.js','.css','.html','.canvas'];
  if (!extensions.any(lower.endsWith)) {
    return const ConflictReview(textEditable: false);
  }
  final local = _strictText(conflict.local);
  final remote = _strictText(conflict.remote);
  if (local == null || remote == null) {
    return const ConflictReview(textEditable: false);
  }
  final base = conflict.base == null ? null : _strictText(conflict.base!);
  final suggestion = base == null ? null : conflict.path == careJournalPath
      ? suggestAppendOnlyCareMerge(base,local,remote)
      : conflict.path.startsWith('$lifeTechnicalFolder/')
          ? _suggestTechnicalAppendMerge(base,local,remote) : null;
  return ConflictReview(
    textEditable: true,
    localText: local,
    remoteText: remote,
    baseText: base,
    suggestedText: suggestion,
  );
}

String? _strictText(List<int> source) {
  try {
    var value = utf8.decode(source);
    if (value.codeUnits.contains(0)) return null;
    // Keep an existing UTF-8 BOM if the decoder consumed it.
    if (source.length >= 3 && source[0] == 0xef && source[1] == 0xbb &&
        source[2] == 0xbf && !value.startsWith('\ufeff')) {
      value = '\ufeff$value';
    }
    return value;
  } on FormatException {
    return null;
  }
}

String? _suggestTechnicalAppendMerge(String base,String local,String remote){
  String? newline(String source){
    if(!source.contains('\r'))return '\n';
    final remainder=source.replaceAll('\r\n','');
    return remainder.contains('\r')||remainder.contains('\n')?null:'\r\n';
  }
  final style=newline(base);
  if(style==null||newline(local)!=style||newline(remote)!=style)return null;
  final b=_technicalJournal(base,style),l=_technicalJournal(local,style),r=_technicalJournal(remote,style);
  bool same(List<String> first,List<String> second){
    if(first.length!=second.length)return false;
    for(var i=0;i<first.length;i++){if(first[i]!=second[i])return false;}
    return true;
  }
  if(b==null||l==null||r==null||
      !same(b.prefix,l.prefix)||!same(b.prefix,r.prefix)||
      !same(b.tail,l.tail)||!same(b.tail,r.tail)||
      l.rows.length<b.rows.length||r.rows.length<b.rows.length||
      !same(b.rows,l.rows.take(b.rows.length).toList())||
      !same(b.rows,r.rows.take(b.rows.length).toList())) { return null; }
  final result=[...b.rows,...r.rows.skip(b.rows.length)];
  final known={...r.byId};
  for(final row in l.rows.skip(b.rows.length)){
    final id=_eventId(row)!;
    final other=known[id];
    if(other!=null&&other!=row)return null;
    if(other==null){result.add(row);known[id]=row;}
  }
  return [...b.prefix,...result,...b.tail].join(style);
}

String? _eventId(String row){
  try{
    final value=jsonDecode(row);
    if(value is! Map||value['id'] is! String||value['type'] is! String||
        value['path'] is! String||value['at'] is! String) { return null; }
    final id=value['id'] as String;
    if(id.trim().isEmpty||(value['type'] as String).trim().isEmpty||
       (value['path'] as String).trim().isEmpty||DateTime.tryParse(value['at'] as String)==null) { return null; }
    return id;
  }catch(_){return null;}
}

({List<String> prefix,List<String> rows,List<String> tail,Map<String,String> byId})? _technicalJournal(String source,String newline){
  final lines=source.split(newline);
  final start=lines.indexOf('```jsonl');
  if(start<0||lines.where((line)=>line=='```jsonl').length!=1)return null;
  final end=lines.indexOf('```',start+1);
  if(end<0)return null;
  final rows=lines.sublist(start+1,end),byId=<String,String>{};
  for(final row in rows){
    final id=_eventId(row);
    if(id==null||byId.containsKey(id))return null;
    byId[id]=row;
  }
  return(prefix:lines.sublist(0,start+1),rows:rows,tail:lines.sublist(end),byId:byId);
}
