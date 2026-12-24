import 'package:flutter_test/flutter_test.dart';
import 'package:pavel_vault/src/core/markdown/obsidian_parser.dart';
import 'package:pavel_vault/src/core/vault/vault_models.dart';
import 'package:pavel_vault/src/core/vault/reading_progress.dart';

ParsedNote book(String name){
 final parser=ObsidianParser();
 return parser.parse(VaultDocument(path:'Areas/Книги/$name.md',
  bytes:parser.encode('# $name'),modifiedAt:DateTime.utc(2026,12,25)));
}
ReadingProgressRecord progress(String title,int page,int? total,int day)=>ReadingProgressRecord(
 targetPath:'Areas/Книги/$title.md',sourcePath:'record-$title.md',currentPage:page,totalPages:total,
 occurredAt:DateTime(2026,12,day),createdAt:DateTime(2026,12,day),comment:'');
void main(){
 test('resume shelf uses exact present book records, latest first, not complete or paused',(){
  final books=[book('A'),book('B'),book('C'),book('D')];
  final records={for(final p in [progress('A',20,100,20),progress('B',15,null,22),
    progress('C',100,100,24),progress('D',3,20,25),progress('missing',2,100,25)])p.targetPath:p};
  final results=recentUnfinishedBooks(books,records,excludedPaths:{books.last.document.path});
  expect(results.map((item)=>item.note.title),['B','A']);
  expect(results.first.progress.totalPages,isNull);
 });
}
