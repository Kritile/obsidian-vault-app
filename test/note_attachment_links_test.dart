import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pavel_vault/src/app/providers.dart';
import 'package:pavel_vault/src/app/sync_controller.dart';
import 'package:pavel_vault/src/core/sync/webdav_profile.dart';
import 'package:pavel_vault/src/app/vault_controller.dart';
import 'package:pavel_vault/src/core/crypto/encrypted_object_store.dart';
import 'package:pavel_vault/src/core/vault/vault_models.dart';
import 'package:pavel_vault/src/features/vault/note_screen.dart';

class _DraftStore extends EncryptedObjectStore {
  @override Future<Uint8List?> read(String key)async=>null;
  @override Future<void> write(String key,Uint8List clearBytes)async{}
  @override Future<void> remove(String key)async{}
}

class _RemoteVault extends VaultController {
  @override
  Future<VaultFileMetadata?> fileMetadata(String path)async=>VaultFileMetadata(path:path,contentHash:null,size:3,remoteOnly:true);
}
class _DownloadSync extends SyncController {
  _DownloadSync(super.vault,this.file);
  final VaultDocument file;
  int calls=0;
  EncryptedObjectStore? captured;
  @override
  Future<VaultDocument> downloadAttachment(String path,{bool pin=false,EncryptedObjectStore? expectedStore})async{
    calls++;captured=expectedStore;return file;
  }
}
void main(){
  testWidgets('cloud-only attachment link stays offline until explicit download and captures profile store',(tester)async{
    final vault=_RemoteVault()..ready=true..store=_DraftStore();
    final note=VaultDocument(path:'Note.md',bytes:vault.parser.encode('# Note\n[[Guide.pdf]]'),modifiedAt:DateTime(2026));
    final remote=VaultDocument(path:'Guide.pdf',bytes:Uint8List(0),modifiedAt:DateTime(2026),metadataOnly:true,remoteOnly:true);
    final local=remote.copyWith(bytes:Uint8List.fromList([1,2,3]),metadataOnly:false,remoteOnly:false);
    vault.index.rebuild([note,remote]);
    final sync=_DownloadSync(vault,local)..activeProfile=WebDavProfile(id:'demo',name:'Demo',baseUrl:Uri.parse('https://example.test/'),username:'u',password:'p');
    await tester.pumpWidget(ProviderScope(overrides:[
      vaultControllerProvider.overrideWith((ref)=>vault),syncControllerProvider.overrideWith((ref)=>sync),
    ],child:MaterialApp(home:NoteScreen(note:vault.index.byPath('Note.md')!))));
    await tester.pumpAndSettle();
    tester.widget<MarkdownBody>(find.byType(MarkdownBody).first).onTapLink!('Guide.pdf','vault:Guide.pdf','');
    await tester.pumpAndSettle();
    expect(find.text('В облаке'),findsOneWidget);
    expect(sync.calls,0);
    await tester.tap(find.text('Загрузить из WebDAV'));await tester.pumpAndSettle();
    expect(sync.calls,1);
    expect(identical(sync.captured,vault.store),isTrue);
    expect(find.text('Локальная копия'),findsOneWidget);
    expect(tester.takeException(),isNull);
  });

  testWidgets('a note attachment link resolves same folder before ambiguous basenames',(tester)async{
    final vault=VaultController()..ready=true..store=_DraftStore();
    VaultDocument doc(String path,String content)=>VaultDocument(path:path,bytes:vault.parser.encode(content),modifiedAt:DateTime(2026));
    vault.index.rebuild([
      doc('Folder/Note.md','# Note\n[[a.txt]]'),
      doc('Folder/a.txt','A'),doc('Other/a.txt','B'),
    ]);
    await tester.pumpWidget(ProviderScope(overrides:[
      vaultControllerProvider.overrideWith((ref)=>vault),
    ],child:MaterialApp(home:NoteScreen(note:vault.index.byPath('Folder/Note.md')!))));
    await tester.pumpAndSettle();
    tester.widget<MarkdownBody>(find.byType(MarkdownBody).first).onTapLink!('a.txt','vault:a.txt','');
    await tester.pumpAndSettle();
    expect(find.text('Сведения о файле'),findsOneWidget);
    expect(find.text('Folder/a.txt'),findsOneWidget);
    expect(find.text('Other/a.txt'),findsNothing);
    expect(tester.takeException(),isNull);
  });
  testWidgets('ambiguous and external link targets never open arbitrary local files',(tester)async{
    final vault=VaultController()..ready=true..store=_DraftStore();
    VaultDocument doc(String path,String content)=>VaultDocument(path:path,bytes:vault.parser.encode(content),modifiedAt:DateTime(2026));
    vault.index.rebuild([
      doc('Note.md','# Note\n[[a.txt]]'),
      doc('Folder/a.txt','A'),doc('Other/a.txt','B'),
    ]);
    await tester.pumpWidget(ProviderScope(overrides:[
      vaultControllerProvider.overrideWith((ref)=>vault),
    ],child:MaterialApp(home:NoteScreen(note:vault.index.byPath('Note.md')!))));
    await tester.pumpAndSettle();
    final onTap=tester.widget<MarkdownBody>(find.byType(MarkdownBody).first).onTapLink!;
    onTap('a.txt','vault:a.txt','');
    await tester.pumpAndSettle();
    expect(find.text('Сведения о файле'),findsNothing);
    expect(find.textContaining('Неоднозначная ссылка'),findsOneWidget);
    onTap('external','https://example.test/a.txt','');await tester.pumpAndSettle();
    expect(find.text('Сведения о файле'),findsNothing);
    expect(tester.takeException(),isNull);
  });
}
