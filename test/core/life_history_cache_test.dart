import 'package:flutter_test/flutter_test.dart';
import 'package:pavel_vault/src/core/markdown/obsidian_parser.dart';
import 'package:pavel_vault/src/core/markdown/work_entry_codec.dart';
import 'package:pavel_vault/src/core/vault/life_history_cache.dart';
import 'package:pavel_vault/src/core/vault/vault_index.dart';
import 'package:pavel_vault/src/core/vault/vault_models.dart';

void main(){
  test('history memoization invalidates on index revision, exclusions, workspace and clear',(){
    final parser=ObsidianParser();
    VaultDocument doc(String path,String title)=>VaultDocument(path:path,bytes:parser.encode('---\ntype: life-event\noccurred_at: 2026-12-24T11:00:00\n---\n# $title'),modifiedAt:DateTime(2026));
    final index=VaultIndex(parser,WorkEntryCodec())..rebuild([doc('Inbox/a.md','A')]);
    final cache=LifeHistoryCache();
    final a=cache.read(index,[]);
    expect(a.single.title,'A');
    expect(identical(cache.read(index,[]),a),isTrue);
    index.rebuild([doc('Inbox/a.md','Updated'),doc('Areas/Private/b.md','Private')]);
    final b=cache.read(index,[]);
    expect(identical(a,b),isFalse);
    expect(b.map((e)=>e.title),containsAll(['Updated','Private']));
    final filtered=cache.read(index,['Areas/Private']);
    expect(filtered.single.title,'Updated');
    expect(identical(cache.read(index,['Areas/Private']),filtered),isTrue);
    final other=VaultIndex(parser,WorkEntryCodec())..rebuild([doc('Inbox/c.md','Other')]);
    final changed=cache.read(other,[]);
    expect(changed.single.title,'Other');
    cache.clear();
    expect(identical(cache.read(other,[]),changed),isFalse);
  });
}
