import 'dart:async';
import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pavel_vault/src/app/providers.dart';
import 'package:pavel_vault/src/app/sync_controller.dart';
import 'package:pavel_vault/src/app/settings_controller.dart';
import 'package:pavel_vault/src/app/vault_controller.dart';
import 'package:pavel_vault/src/core/crypto/credential_store.dart';
import 'package:pavel_vault/src/core/crypto/encrypted_object_store.dart';
import 'package:pavel_vault/src/core/vault/vault_models.dart';
import 'package:pavel_vault/src/features/vault/note_screen.dart';

class _LocalVault extends VaultController {
  @override
  Future<VaultDocument?> read(String path) async => null;
}
class _DraftStore extends EncryptedObjectStore {
  @override
  Future<Uint8List?> read(String key) async=>null;
  @override
  Future<void> write(String key,Uint8List clearBytes) async {}
  @override
  Future<void> remove(String key) async {}
}
class _Sync extends SyncController {
  _Sync(super.vault);
  final writes=<String>[];
  @override
  Future<void> saveAttachment(String path,Uint8List bytes) async {writes.add(path);}
  @override
  Future<void> saveAttachmentIfAbsent(String path,Uint8List bytes,{required EncryptedObjectStore expectedStore})async{writes.add(path);}
}

void main(){
  testWidgets('YAML property dialog keeps its controller alive through reverse route animation',(tester)async{
    final vault=_LocalVault()..ready=true..store=_DraftStore();
    final note=vault.parser.parse(VaultDocument(path:'Note.md',bytes:vault.parser.encode('---\nstatus: draft\n---\n# Original'),
      modifiedAt:DateTime(2026),contentHash:'hash'));
    final sync=_Sync(vault);
    await tester.pumpWidget(ProviderScope(overrides:[
      vaultControllerProvider.overrideWith((ref)=>vault),syncControllerProvider.overrideWith((ref)=>sync),
    ],child:MaterialApp(home:NoteScreen(note:note))));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.edit_outlined));await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.tune));await tester.pumpAndSettle();
    final field=find.byWidgetPredicate((w)=>w is TextField&&w.decoration?.labelText=='status');
    await tester.enterText(field,'published');
    await tester.tap(find.text('Применить'));await tester.pumpAndSettle();
    expect(tester.takeException(),isNull);
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text,contains('published'));
    await tester.pumpWidget(const SizedBox());await tester.pump();
  });
  testWidgets('file picker returning after profile switch cannot write or insert link',(tester)async{
    final vault=_LocalVault()..ready=true..store=_DraftStore();
    final note=vault.parser.parse(VaultDocument(path:'Note.md',bytes:vault.parser.encode('# Original'),
      modifiedAt:DateTime(2026),contentHash:'hash'));
    final sync=_Sync(vault);final settings=SettingsController(CredentialStore(),vault);
    final file=Completer<FilePickerResult?>();
    await tester.pumpWidget(ProviderScope(overrides:[
      vaultControllerProvider.overrideWith((ref)=>vault),syncControllerProvider.overrideWith((ref)=>sync),
      settingsControllerProvider.overrideWith((ref)=>settings),
    ],child:MaterialApp(home:NoteScreen(note:note,pickAttachment:()=>file.future))));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.edit_outlined));await tester.pumpAndSettle();
    final originalController=tester.widget<TextField>(find.byType(TextField)).controller!;
    await tester.tap(find.byIcon(Icons.attach_file));await tester.pump();
    vault.store=_DraftStore();
    file.complete(FilePickerResult([PlatformFile(name:'sample.png',size:3,bytes:Uint8List.fromList([1,2,3]))]));
    await tester.pumpAndSettle();
    expect(sync.writes,isEmpty);
    expect(originalController.text,'# Original');
    // The old editor is retained unchanged but must no longer expose the
    // previous workspace's text after the store has switched.
    expect(find.byType(TextField),findsNothing);
    expect(find.text('Хранилище закрыто или переключено'),findsOneWidget);
    expect(tester.takeException(),isNull);
    await tester.pumpWidget(const SizedBox());await tester.pump();
  });
}
