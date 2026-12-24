import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:pavel_vault/src/core/markdown/obsidian_parser.dart';
import 'package:pavel_vault/src/core/vault/life_hub.dart';
import 'package:pavel_vault/src/core/vault/reading_progress.dart';
import 'package:pavel_vault/src/core/vault/vault_models.dart';

const target='Areas/Книги/Book.md';
ParsedNote entry(String id,int pages,int? total,String when,{String? created,String targetPath=target,String comment=''}) {
  final fields=<String,Object?>{
    'type':'vault-action','section':'books','action':readingProgressAction,
    'target_path':targetPath,'target_title':'Book',
    'day':when.substring(0,10),'occurred_at':when,'created':created??'$when:00',
    'current_page':pages,'comment':comment,
  };
  if(total!=null) fields['total_pages']=total;
  return ObsidianParser().parse(VaultDocument(path:'$actionJournalFolder/$id.md',
    bytes:Uint8List.fromList(utf8.encode(lifeMarkdown(fields,readingProgressAction))),modifiedAt:DateTime(2026,12,24)));
}
void main() {
  test('book progress is exact and unknown total never invents a percent', () {
    final a=parseReadingProgress(entry('a',42,null,'2026-12-24T10:00'))!;
    final b=parseReadingProgress(entry('b',42,200,'2026-12-24T10:00',comment:'Good'))!;
    expect(a.fraction,isNull);
    expect(a.currentPage,42);
    expect(b.fraction,0.21);
    expect(readingProgressDetail(b),'Стр. 42 / 200 · Good');
    expect(readingProgressDetail(a),'Стр. 42');
    expect(validReadingPages(0,null),isTrue);
    expect(validReadingPages(201,200),isFalse);
    expect(validReadingPages(-1,null),isFalse);
    expect(validReadingPages(0,0),isFalse);
  });
  test('latest valid matching progress ignores future and malformed entries, breaks same-minute tie', () {
    final records=[
      entry('old',12,200,'2026-12-22T10:00'),
      entry('latest-a',21,200,'2026-12-24T10:00',created:'2026-12-24T10:00:01'),
      entry('latest-b',23,200,'2026-12-24T10:00',created:'2026-12-24T10:00:05'),
      entry('future',99,200,'2026-12-25T10:00'),
      entry('invalid',999,200,'2026-12-24T11:00'),
      entry('bad-date',30,200,'2026-02-31T10:00'),
      entry('other',50,null,'2026-12-24T09:00',targetPath:'Areas/Книги/Other.md'),
    ];
    final latest=latestReadingProgress(records,DateTime(2026,12,24,12));
    expect(latest[target]?.currentPage,23);
    expect(latest['Areas/Книги/Other.md']?.currentPage,50);
    expect(parseReadingProgress(entry('outside',20,200,'2026-12-24T10:00',targetPath:'Areas/Other.md')),isNull);
  });
  test('life log includes actual page progress and never creates a completed status', () {
    final valid=entry('valid',200,200,'2026-12-24T10:00');
    final invalid=entry('invalid',201,200,'2026-12-24T11:00');
    final events=lifeHistory([valid,invalid]);
    expect(events,hasLength(1));
    expect(events.single.title,'Прогресс чтения · Book');
    expect(events.single.detail,'Стр. 200 / 200');
    expect(events.single.type,'collection');
  });
}
