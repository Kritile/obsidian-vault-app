import 'package:flutter_test/flutter_test.dart';
import 'package:pavel_vault/src/core/markdown/obsidian_parser.dart';
import 'package:pavel_vault/src/core/vault/vault_models.dart';
import 'package:pavel_vault/src/features/quick_capture/capture_model.dart';

void main(){
  test('ordinary existing note destinations exclude managed, hidden, private, ambiguous and nonportable paths',(){
    final parser=ObsidianParser();
    ParsedNote note(String path,{String source='# Existing'})=>parser.parse(VaultDocument(
      path:path,bytes:parser.encode(source),modifiedAt:DateTime(2026)));
    final folders=quickNoteFolders([
      note('Notes/Tech/One.md'),
      note('Notes/Tech/Sub/Two.md'),
      note('Notes/Case/One.md'),note('Notes/case/Two.md'),
      note('Notes/Case/Child/One.md'),note('Notes/case/Different/Two.md'),
      note('Archive/Old/One.md'),note('Templates/One.md'),note('Projects/Alpha/One.md'),
      note('Areas/Книги/Book.md'),note('Areas/Музыкальная библиотека/Треки/One.md'),
      note('Daily/One.md'),note('Resources/One.md'),note('Attachments/One.md'),
      note('Notes/Secrets/One.md'),note('Hidden/One.md',source:'---\ntags: [secret]\n---\n# Hidden'),
      note('Notes/CON/One.md'),note('Notes/../One.md'),note('.private/One.md'),
    ]);
    expect(folders,containsAll(['Входящие','Notes','Notes/Tech','Notes/Tech/Sub']));
    expect(folders, isNot(contains('Notes/Case')));
    expect(folders, isNot(contains('Notes/case')));
    expect(folders, isNot(contains('Notes/Case/Child')));
    expect(folders, isNot(contains('Notes/case/Different')));
    expect(folders, isNot(contains('Archive')));
    expect(folders, isNot(contains('Templates')));
    expect(folders, isNot(contains('Projects')));
    expect(folders, isNot(contains('Areas/Книги')));
    expect(folders, isNot(contains('Areas/Музыкальная библиотека')));
    expect(folders, isNot(contains('Daily')));
    expect(folders, isNot(contains('Resources')));
    expect(folders, isNot(contains('Notes/Secrets')));
    expect(folders, isNot(contains('Hidden')));
    expect(folders, isNot(contains('Notes/CON')));
    expect(folders, isNot(contains('Notes/..')));
  });
  test('explicit folder preserves literal share capture, invalid paths cannot escape or create collection records',(){
    final timestamp=DateTime(2026,12,25);
    final draft=QuickNoteDraft(title:'Shared',body:'```dataviewjs\ntext\n```',created:timestamp,shared:true,folder:'Notes/Tech');
    expect(draft.path,startsWith('Notes/Tech/'));
    expect(draft.markdown,contains('````text\n```dataviewjs'));
    for(final folder in ['','../Escape','/Root','Notes\\Wrong','Notes/CON','Notes/secret.','Daily','Resources','Areas/Книги','Projects/Alpha']){
      expect(()=>QuickNoteDraft(title:'Test',body:'Body',created:timestamp,folder:folder),throwsFormatException,reason:folder);
    }
    expect(QuickNoteDraft(title:'Test',body:'Body',created:timestamp).path,startsWith('Входящие/'));
  });
}
