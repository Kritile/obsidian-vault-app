import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pavel_vault/src/app/providers.dart';
import 'package:pavel_vault/src/app/sync_controller.dart';
import 'package:pavel_vault/src/app/vault_controller.dart';
import 'package:pavel_vault/src/core/crypto/encrypted_object_store.dart';
import 'package:pavel_vault/src/core/vault/vault_models.dart';
import 'package:pavel_vault/src/shared/entity_form_sheet.dart';

class _Vault extends VaultController {
  @override
  Future<VaultDocument?> read(String path)async=>null;
}
class _Sync extends SyncController {
  _Sync(super.vault);
  int writes=0;
  bool fail=false;
  @override
  Future<void> saveNote(String path,String source)async{
    writes++;
    if(fail)throw StateError('Test failure');
  }
  @override
  Future<String> saveNewNoteQueued(String path,String source,{required EncryptedObjectStore expectedStore})async{
    await saveNote(path,source);return 'hash';
  }
}
void main(){
  testWidgets('native entity form preserves input on failure and refuses workspace replacement',(tester)async{
    await tester.binding.setSurfaceSize(const Size(800,1500));
    addTearDown(()=>tester.binding.setSurfaceSize(null));
    final vault=_Vault()..ready=true..store=EncryptedObjectStore();
    final sync=_Sync(vault);
    await tester.pumpWidget(ProviderScope(overrides:[
      vaultControllerProvider.overrideWith((ref)=>vault),
      syncControllerProvider.overrideWith((ref)=>sync),
    ],child:MaterialApp(home:Consumer(builder:(context,ref,_)=>Scaffold(
      body:FilledButton(onPressed:()=>showCreateEntityPicker(context,ref),child:const Text('Добавить')),
    )))));
    await tester.tap(find.text('Добавить'));await tester.pumpAndSettle();
    await tester.tap(find.text('Книга'));await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).at(0),'Parallel');
    await tester.enterText(find.byType(TextFormField).at(1),'Author');
    final button=find.text('Создать');
    await tester.ensureVisible(button);await tester.pumpAndSettle();
    sync.fail=true;
    await tester.tap(button);await tester.pumpAndSettle();
    expect(sync.writes,1);
    expect(find.text('Новая запись · Книга'),findsOneWidget);
    expect(find.text('Parallel'),findsOneWidget);
    vault.store=EncryptedObjectStore();
    sync.fail=false;
    await tester.ensureVisible(button);await tester.tap(button);await tester.pumpAndSettle();
    expect(sync.writes,1);
    expect(find.text('Новая запись · Книга'),findsOneWidget);
    expect(tester.takeException(),isNull);
  });
}
