import 'package:flutter_test/flutter_test.dart';
import 'package:pavel_vault/src/core/markdown/obsidian_parser.dart';
import 'package:pavel_vault/src/core/vault/vault_models.dart';
import 'package:pavel_vault/src/core/vault/vault_tags.dart';

void main(){
  final parser=ObsidianParser();
  ParsedNote note(String path,String tags)=>parser.parse(VaultDocument(
    path:path,bytes:parser.encode('---\ntags: [$tags]\n---\n# Note'),modifiedAt:DateTime(2026,12,25)));
  test('counts unique paths and nested boundaries, not private or phantom tags',(){
    final alpha=note('Notes/Alpha.md','Work, work, work/frontend');
    final beta=note('Notes/Beta.md','work/backend');
    final sibling=note('Notes/Sibling.md','workshop');
    final private=note('Notes/Private.md','"#secret", work, hidden');
    final archived=note('Archive/Old.md','work, archived');
    final credential=note('Credentials/Hidden.md','work, hidden');
    final all=[alpha,alpha,beta,sibling,private,archived,credential];
    final facets=VaultTagFilter.facets(all);
    final work=facets.singleWhere((value)=>value.tag=='work');
    expect(work.exactCount,1);expect(work.nestedCount,2);
    expect(facets.map((value)=>value.tag),['work','work/backend','work/frontend','workshop']);
    expect(all.where(const VaultTagFilter('WORK').matches),[alpha,alpha]);
    expect(all.where(const VaultTagFilter('work',includeNested:true).matches),[alpha,alpha,beta]);
  });
  test('normalizes valid tags without folding distinct Cyrillic identity',(){
    expect(normalizeVaultTag(' #Work/Frontend '),'work/frontend');
    expect(normalizeVaultTag('work//frontend'),isNull);
    expect(normalizeVaultTag('two words'),isNull);
    expect(normalizeVaultTag('Ёлка'),'ёлка');
    final parent=VaultTagFilter.facets([note('Notes/N.md','a/b/c')]);
    expect(parent.first.tag,'a');expect(parent.first.exactCount,0);expect(parent.first.nestedCount,1);
  });
}
