import 'package:flutter_test/flutter_test.dart';
import 'package:pavel_vault/src/core/markdown/obsidian_parser.dart';
import 'package:pavel_vault/src/core/vault/vault_models.dart';
import 'package:pavel_vault/src/core/vault/life_hub.dart';
import 'package:pavel_vault/src/core/vault/film_watch.dart';

void main(){
  final parser=ObsidianParser(),now=DateTime(2026,12,25,12);
  ParsedNote film(String path,String title,{String status=''})=>parser.parse(VaultDocument(
    path:path,bytes:parser.encode(lifeMarkdown({'status':status,'title':title},title)),modifiedAt:now));
  LifeEvent event(String path,String action,DateTime date,{String? source,bool precise=true})=>LifeEvent(
    type:'collection',title:'$action · Film',path:path,date:date,hasTime:precise,recordPath:source);
  test('film facts use exact paths, explicit plans and actual record dates without inventing watch counts',(){
    const a='Areas/Фильмы/A.md',b='Areas/Фильмы/B.md',c='Areas/Фильмы/C.md',d='Areas/Фильмы/D.md';
    final first=event(a,'Посмотрел',DateTime(2026,12,21,10),source:'record/a.md');
    final second=event(a,'Посмотрел',DateTime(2026,12,22,10),source:'record/b.md');
    final facts=filmWatchFacts([
      film(a,'Ёлка',status:'watched'),film(b,'Ёлка',status:'planned'),
      film(c,'Undated',status:'watched'),film(d,'Unknown'),
    ],[first,first,second,event(a,'В планах',DateTime(2026,12,24,10),source:'record/plan.md'),
      event(b,'Посмотрел',DateTime(2027,1,1),source:'record/future.md'),
      event('Areas/Фильмы/Missing.md','Посмотрел',DateTime(2026,12,24)),
    ],now);
    expect(filterFilmWatchFacts(facts,filter:'planned',query:'елка').map((item)=>item.note.document.path),[a,b]);
    final history=filterFilmWatchFacts(facts,filter:'history');
    expect(history.map((item)=>item.note.document.path),[a,c]);
    expect(history.first.watchRecords,hasLength(2));
    expect(history.first.lastWatched?.sourcePath,'record/b.md');
    expect(history.last.lastWatched,isNull);
    expect(filterFilmWatchFacts(facts,filter:'unknown').single.note.document.path,d);
  });
  test('date-only conflicting actions and exact simultaneous actions are not treated as an ordered plan',(){
    const a='Areas/Фильмы/A.md',b='Areas/Фильмы/B.md',c='Areas/Фильмы/C.md';
    final facts=filmWatchFacts([film(a,'A'),film(b,'B'),film(c,'C')],[
      event(a,'Посмотрел',DateTime(2026,12,24),precise:false),
      event(a,'В планах',DateTime(2026,12,24,10),source:'plan.md'),
      event(b,'Посмотрел',DateTime(2026,12,24,10),source:'watch.md'),
      event(b,'В планах',DateTime(2026,12,24,10),source:'plan2.md'),
      event(c,'Посмотрел',DateTime(2026,12,24,9),source:'watch2.md'),
      event(c,'В планах',DateTime(2026,12,24,11),source:'plan3.md'),
    ],now);
    expect(facts.where((fact)=>fact.state==FilmWatchState.ambiguous).map((fact)=>fact.note.document.path),[a,b]);
    expect(filterFilmWatchFacts(facts,filter:'planned').single.note.document.path,c);
    expect(filterFilmWatchFacts(facts,filter:'history'),hasLength(3));
  });
}
