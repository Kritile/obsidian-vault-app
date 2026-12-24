import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:pavel_vault/src/core/sync/conflict_review.dart';
import 'package:pavel_vault/src/core/sync/sync_models.dart';
import 'package:pavel_vault/src/core/vault/life_hub.dart';

Uint8List bytes(String value)=>Uint8List.fromList(utf8.encode(value));
SyncConflict textConflict(String path,String local,String remote,String? base)=>
  SyncConflict(path:path,local:bytes(local),remote:bytes(remote),base:base==null?null:bytes(base));

void main() {

  test('technical life journal suggestion preserves both appended immutable event IDs',(){
    String row(String id,String path)=>jsonEncode({'id':id,'type':'edit','path':path,'at':'2026-12-24T08:30:00Z','title':'Edit'});
    final a=row('base','Areas/A.md'),b=row('local','Areas/B.md'),c=row('remote','Areas/C.md');
    String journal(List<String> rows)=>'# Events\n\n```jsonl\n${rows.join('\n')}\n```\n\nFooter';
    final base=journal([a]),local=journal([a,b]),remote=journal([a,c]);
    final path='$lifeTechnicalFolder/day-device.md';
    final merged=inspectConflict(textConflict(path,local,remote,base)).suggestedText;
    expect(merged,journal([a,c,b]));
    expect(inspectConflict(textConflict(path,local,local,base)).suggestedText,local);
    expect(inspectConflict(textConflict(path,local,journal([a,row('local','Areas/D.md')]),base)).suggestedText,isNull);
    expect(inspectConflict(textConflict(path,journal([row('base','Changed'),b]),remote,base)).suggestedText,isNull);
    expect(inspectConflict(textConflict(path,local,remote.replaceFirst('Footer','Changed'),base)).suggestedText,isNull);
    expect(inspectConflict(textConflict(path,local,remote,null)).suggestedText,isNull);
  });

  test('binary and malformed text cannot be edited or coerced into text', () {
    final binary=inspectConflict(textConflict('Attachments/photo.png','abc','def',null));
    expect(binary.textEditable,isFalse);
    expect(binary.localText,isNull);
    expect(binary.suggestedText,isNull);
    final malformed=inspectConflict(SyncConflict(path:'Note.md',local:Uint8List.fromList([0xff]),
      remote:bytes('valid'),base:null));
    expect(malformed.textEditable,isFalse);
    final valid=inspectConflict(textConflict('Note.md','one','two','base'));
    expect(valid.textEditable,isTrue);
    expect(valid.localText,'one');
    expect(valid.remoteText,'two');
    expect(valid.baseText,'base');
    expect(valid.suggestedText,isNull);
  });

  test('three-way care journal suggestion keeps both append-only contributions and tail', () {
    const header='# Care\n\n| Дата | Особь | Событие | Результат | Комментарий |\n| --- | --- | --- | --- | --- |\n\nFooter intact';
    final base=appendCareJournal(header,path:'Areas/Паукообразные/Животные/A.md',id:'A',action:'Наблюдение',
      at:DateTime(2026,12,23,10),comment:'base');
    final local=appendCareJournal(base,path:'Areas/Паукообразные/Животные/A.md',id:'A',action:'Корм предложен',
      at:DateTime(2026,12,24,10),comment:'local');
    final remote=appendCareJournal(base,path:'Areas/Паукообразные/Животные/B.md',id:'B',action:'Вода проверена',
      at:DateTime(2026,12,24,11),comment:'remote');
    final review=inspectConflict(textConflict(careJournalPath,local,remote,base));
    expect(review.textEditable,isTrue);
    expect(review.suggestedText,isNotNull);
    final merged=review.suggestedText!;
    expect(readCareJournal(merged).map((e)=>e.detail).toSet(),{'base','remote','local'});
    expect(merged.endsWith('Footer intact'),isTrue);
    expect(inspectConflict(textConflict(careJournalPath,local,local,base)).suggestedText,local);
    expect(inspectConflict(textConflict(careJournalPath,local.replaceFirst('base','edited'),remote,base)).suggestedText,isNull);
    expect(inspectConflict(textConflict(careJournalPath,local,remote.replaceFirst('Footer intact','Changed'),base)).suggestedText,isNull);
    expect(inspectConflict(textConflict(careJournalPath,local,remote,null)).suggestedText,isNull);
  });
}
