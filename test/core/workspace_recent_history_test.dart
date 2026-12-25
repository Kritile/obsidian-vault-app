import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:pavel_vault/src/core/crypto/encrypted_object_store.dart';
import 'package:pavel_vault/src/core/markdown/obsidian_parser.dart';
import 'package:pavel_vault/src/core/vault/vault_models.dart';
import 'package:pavel_vault/src/core/vault/workspace_recent_history.dart';

class _Store extends EncryptedObjectStore{
  final values=<String,Uint8List>{};
  final started=Completer<void>(),release=Completer<void>();
  bool gate=false;
  @override Future<Uint8List?> read(String key)async{
    if(gate&&key==workspaceRecentKey){gate=false;started.complete();await release.future;}
    return values[key];
  }
  @override Future<void> write(String key,Uint8List bytes)async{values[key]=Uint8List.fromList(bytes);}
  @override Future<void> remove(String key)async{values.remove(key);}
}
ParsedNote note(String path,{String source='# Test'})=>ObsidianParser().parse(VaultDocument(
  path:path,bytes:Uint8List.fromList(utf8.encode(source)),modifiedAt:DateTime.utc(2026)));

void main(){
  test('recent codec is bounded, deduplicated and rejects unsafe paths or malformed state',(){
    final state=WorkspaceRecents(['A/First.md','A/First.md','Archive/Old.md','../escape.md','/absolute.md','A\\B.md',
      for(var i=0;i<30;i++)'Notes/$i.md']);
    expect(state.paths.length,20);
    expect(state.paths.first,'A/First.md');
    expect(state.paths, isNot(contains('Archive/Old.md')));
    expect(state.paths,isNot(contains('../escape.md')));
    expect(state.paths,isNot(contains('/absolute.md')));
    expect(state.paths,isNot(contains('A\\B.md')));
    expect(WorkspaceRecents.decode(state.encode()).paths,state.paths);
    expect(WorkspaceRecents.decode(Uint8List.fromList([0xff])).paths,isEmpty);
  });
  test('record and clear serialize per store and do not lose later opens',()async{
    final store=_Store()..gate=true;
    final history=WorkspaceRecentHistory(store);
    final first=history.record(note('A/First.md'),current:()=>true);
    await store.started.future;
    final second=WorkspaceRecentHistory(store).record(note('B/Second.md'),current:()=>true);
    final cleared=history.clear(current:()=>true);
    final third=history.record(note('C/Third.md'),current:()=>true);
    store.release.complete();
    await Future.wait([first,second,cleared,third]);
    expect((await history.read()).paths,['C/Third.md']);
    expect(store.values.keys,[workspaceRecentKey]);
  });
  test('pending open cannot write to a stale workspace; secret, archive and missing data excluded',()async{
    final store=_Store()..gate=true;
    final history=WorkspaceRecentHistory(store);
    var current=true;
    final first=history.record(note('A/First.md'),current:()=>current);
    await store.started.future;
    current=false;store.release.complete();await first;
    expect((await history.read()).paths,isEmpty);
    await history.record(note('Credentials/Private.md'),current:()=>true);
    await history.record(note('Archive/Old.md'),current:()=>true);
    await history.record(note('Notes/Private.md',source:'---\ntags: [secret]\n---\n# Secret'),current:()=>true);
    expect((await history.read()).paths,isEmpty);
  });
}
