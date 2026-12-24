import 'package:flutter_test/flutter_test.dart';
import 'package:pavel_vault/src/core/markdown/obsidian_parser.dart';
import 'package:pavel_vault/src/core/vault/life_hub.dart';
import 'package:pavel_vault/src/core/vault/vault_models.dart';

void main(){
  final parser=ObsidianParser();
  ParsedNote note(String path,String source)=>parser.parse(VaultDocument(
    path:path,bytes:parser.encode(source),modifiedAt:DateTime(2026,12,24)));
  const old='Areas/Паукообразные/Животные/A.md';
  const renamed='Areas/Паукообразные/Животные/B.md';
  final journal=note(careJournalPath,appendCareJournal(
    '# Care\n\n| Дата | Особь | Событие | Результат | Комментарий |\n| --- | --- | --- | --- | --- |\n',
    path:old,id:'LP-01',action:'Наблюдение',at:DateTime(2026,12,24)));
  ParsedNote specimen(String path,String id)=>note(path,'---\ntype: specimen\nid: $id\n---\n# Specimen');
  test('a reused path does not attribute another specimen care history',(){
    final replacement=specimen(old,'LP-02');
    final original=specimen(renamed,'LP-01');
    expect(lifeHistory([journal,replacement,original]).single.path,renamed);
    final unresolved=lifeHistory([journal,replacement]).single;
    expect(unresolved.path,careJournalPath);
    expect(unresolved.sourcePath,careJournalPath);
    expect(unresolved.title,contains('LP-01'));
  });
  test('an exact path with matching identity wins over a duplicate elsewhere',(){
    expect(lifeHistory([journal,specimen(old,'LP-01'),specimen(renamed,'LP-01')]).single.path,old);
  });
}
