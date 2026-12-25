import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pavel_vault/src/app/providers.dart';
import 'package:pavel_vault/src/app/report_controller.dart';
import 'package:pavel_vault/src/app/session_controller.dart';
import 'package:pavel_vault/src/app/settings_controller.dart';
import 'package:pavel_vault/src/core/crypto/credential_store.dart';
import 'package:pavel_vault/src/app/sync_controller.dart';
import 'package:pavel_vault/src/app/vault_controller.dart';
import 'package:pavel_vault/src/core/crypto/encrypted_object_store.dart';
import 'package:pavel_vault/src/core/vault/vault_models.dart';
import 'package:pavel_vault/src/core/vault/life_hub.dart';
import 'package:pavel_vault/src/features/life_hub/music_library_screen.dart';

class _Vault extends VaultController {
  void put(String path,String content){
    final doc=VaultDocument(path:path,bytes:parser.encode(content),modifiedAt:DateTime(2026,12,25),contentHash:'revision');
    index.rebuild([...index.documents.where((item)=>item.path!=path),doc]);notifyListeners();
  }
  @override Future<VaultDocument?> read(String path)async=>index.documentAt(path);
}
class _Sync extends SyncController {
  _Sync(this.source):super(source);
  final _Vault source;
  final writes=<String,String>{};
  @override
  Future<String> saveEditedNoteQueued(String path,String content,{required String expectedHash,
    required EncryptedObjectStore expectedStore})async{
    if(!identical(expectedStore,source.store)||expectedHash!='revision')throw StateError('Stale');
    writes[path]=content;source.put(path,content);return 'revision';
  }
}
void main(){
  testWidgets('manual metadata draft is hidden and never saved when the workspace locks',(tester)async{
    final vault=_Vault()..ready=true..store=EncryptedObjectStore();
    final path='$musicFolder/Треки/manual-private.md';
    vault.put(path,lifeMarkdown({'type':'music-track','track_id':'manual-private','title':'Synthetic private track','artist':'Artist'},'Private body'));
    final sync=_Sync(vault),credentials=CredentialStore();
    final session=SessionController(credentials:credentials,vault:vault,sync:sync,
      settings:SettingsController(credentials,vault),reports:ReportController(vault))
      ..activeProfileId=localWorkspaceId..initialized=true;
    await tester.pumpWidget(ProviderScope(overrides:[
      vaultControllerProvider.overrideWith((ref)=>vault),syncControllerProvider.overrideWith((ref)=>sync),
      sessionControllerProvider.overrideWith((ref)=>session),
    ],child:const MaterialApp(home:MusicLibraryScreen())));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Synthetic private track'));
    await tester.tap(find.text('Synthetic private track'));await tester.pumpAndSettle();
    await tester.tap(find.text('Изменить метаданные'));await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextFormField,'Название'),'Private unsaved draft');
    session.lock();await tester.pumpAndSettle();
    expect(find.text('Private unsaved draft'),findsNothing);
    expect(find.text('Synthetic private track'),findsNothing);
    expect(sync.writes,isEmpty);
    expect(tester.takeException(),isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
  testWidgets('manual music metadata corrects only edited properties without changing ID or status', (tester)async{
    final vault=_Vault()..ready=true..store=EncryptedObjectStore();
    // A native track note with user-authored text and unknown metadata.
    final path='$musicFolder/Треки/manual-one.md';
    vault.put(path,'---\ntype: music-track\ntrack_id: manual-one\ntitle: Old title\nartist: Artist\nalbum: Album\ngenre: Rock\ndownloaded: true\ncustom: preserve\n---\n# Original body\n\nPersonal note.\n');
    final sync=_Sync(vault);
    await tester.binding.setSurfaceSize(const Size(240,1100));
    addTearDown(()=>tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(ProviderScope(overrides:[
      vaultControllerProvider.overrideWith((ref)=>vault),syncControllerProvider.overrideWith((ref)=>sync),
    ],child:const MaterialApp(home:MusicLibraryScreen())));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Old title'));
    await tester.tap(find.text('Old title'));await tester.pumpAndSettle();
    await tester.tap(find.text('Изменить метаданные'));await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextFormField,'Название'),'Correct title');
    await tester.tap(find.widgetWithText(FilledButton,'Сохранить'));await tester.pumpAndSettle();
    expect(sync.writes.keys,[path]);
    final note=vault.index.byPath(path)!;
    expect(note.frontmatter['title'],'Correct title');
    expect(note.frontmatter['track_id'],'manual-one');
    expect(note.frontmatter['downloaded'],isTrue);
    expect(note.frontmatter['custom'],'preserve');
    expect(note.body,'# Original body\n\nPersonal note.\n');
    expect(find.text('Correct title'),findsOneWidget);
    expect(tester.takeException(),isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
