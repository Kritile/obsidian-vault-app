import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pavel_vault/src/app/providers.dart';
import 'package:pavel_vault/src/app/sync_controller.dart';
import 'package:pavel_vault/src/app/vault_controller.dart';
import 'package:pavel_vault/src/core/crypto/encrypted_object_store.dart';
import 'package:pavel_vault/src/core/vault/vault_models.dart';
import 'package:pavel_vault/src/features/vault/note_screen.dart';
import 'package:pavel_vault/src/shared/obsidian_markdown_view.dart';

class _DraftStore extends EncryptedObjectStore {
  @override
  Future<Uint8List?> read(String key) async=>null;
  @override
  Future<void> write(String key,Uint8List clearBytes)async{}
  @override
  Future<void> remove(String key)async{}
}

class _RecordingSync extends SyncController {
  _RecordingSync(super.vault);
  String? saved;
  @override
  Future<String> saveEditedNote(String path,String source,{
    required String expectedHash,required EncryptedObjectStore expectedStore,
  })async{saved=source;return 'new-revision';}
}

void main(){
  testWidgets('rendered checkbox after fenced code maps to the actual raw source marker',(tester)async{
    const source='```text\n- [ ] fake\n```\n\n- [ ] actual\n\n1. [ ] ordered';
    final callbacks=<int>[];
    await tester.pumpWidget(ProviderScope(child:MaterialApp(home:Scaffold(
      body:ObsidianMarkdownView(source:source,onToggleTask:(offset,checked)=>callbacks.add(offset)),
    ))));
    await tester.pumpAndSettle();
    expect(find.byType(Checkbox),findsNWidgets(2));
    await tester.tap(find.byType(Checkbox).first);
    await tester.tap(find.byType(Checkbox).last);
    expect(callbacks,[source.indexOf('[ ] actual')+1,source.indexOf('[ ] ordered')+1]);
  });

  testWidgets('parent and nested rendered checkbox each map to their own source marker',(tester)async{
    const source='- [ ] parent\n  - [ ] child';
    final callbacks=<int>[];
    await tester.pumpWidget(ProviderScope(child:MaterialApp(home:Scaffold(
      body:ObsidianMarkdownView(source:source,onToggleTask:(offset,checked)=>callbacks.add(offset)),
    ))));
    await tester.pumpAndSettle();
    expect(find.byType(Checkbox),findsNWidgets(2));
    await tester.tap(find.byType(Checkbox).first);
    await tester.tap(find.byType(Checkbox).last);
    expect(callbacks,[source.indexOf('[ ] parent')+1,source.indexOf('[ ] child')+1]);
  });

  testWidgets('note preview toggling after YAML and fenced example never modifies the example',(tester)async{
    final vault=VaultController()..ready=true..store=_DraftStore();
    const source='---\ntitle: Test\n---\n\n```text\n- [ ] example\n```\n\n- [ ] real';
    final note=vault.parser.parse(VaultDocument(path:'Note.md',bytes:vault.parser.encode(source),
      modifiedAt:DateTime(2026),contentHash:'hash'));
    final sync=_RecordingSync(vault);
    await tester.pumpWidget(ProviderScope(overrides:[
      vaultControllerProvider.overrideWith((ref)=>vault),syncControllerProvider.overrideWith((ref)=>sync),
    ],child:MaterialApp(home:NoteScreen(note:note))));
    await tester.pumpAndSettle();
    expect(find.byType(Checkbox),findsOneWidget);
    await tester.tap(find.byType(Checkbox));
    await tester.pumpAndSettle();
    expect(sync.saved,source.replaceFirst('[ ] real','[x] real'));
    expect(tester.takeException(),isNull);
  });
  testWidgets('separate Dataview chunks keep exact checkbox offsets and checked state',(tester)async{
    const source='- [ ] before\n\n```dataviewjs\n// - [ ] pretend\n```\n\n- [X] after';
    final callbacks=<(int,bool)>[];
    await tester.pumpWidget(ProviderScope(child:MaterialApp(home:Scaffold(
      body:ObsidianMarkdownView(source:source,onToggleTask:(offset,checked)=>callbacks.add((offset,checked))),
    ))));
    await tester.pumpAndSettle();
    expect(find.byType(Checkbox),findsNWidgets(2));
    await tester.tap(find.byType(Checkbox).first);
    await tester.tap(find.byType(Checkbox).last);
    expect(callbacks,[(source.indexOf('[ ] before')+1,true),(source.indexOf('[X] after')+1,false)]);
    expect(tester.takeException(),isNull);
  });

}
