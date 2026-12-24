import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pavel_vault/src/app/providers.dart';
import 'package:pavel_vault/src/app/sync_controller.dart';
import 'package:pavel_vault/src/app/vault_controller.dart';
import 'package:pavel_vault/src/core/crypto/encrypted_object_store.dart';
import 'package:pavel_vault/src/core/vault/vault_models.dart';
import 'package:pavel_vault/src/features/life_hub/music_library_screen.dart';

class _Vault extends VaultController {
  @override
  Future<VaultDocument?> read(String path)async=>null;
}
class _Sync extends SyncController {
  _Sync(super.vault);
  final writes=<String,String>{};
  bool fail=false;
  @override
  Future<void> saveNote(String path,String source)async{if(fail)throw StateError('Test failure');writes[path]=source;}
  @override
  Future<String> saveNewNoteQueued(String path,String source,{required EncryptedObjectStore expectedStore})async{
    await saveNote(path,source);return 'hash';
  }
}
void main(){

  testWidgets('failed metadata save retains track name and artist for explicit retry',(tester)async{
    final vault=_Vault()..ready=true..store=EncryptedObjectStore();
    final actualSync=_Sync(vault)..fail=true;
    await tester.pumpWidget(ProviderScope(overrides:[
      vaultControllerProvider.overrideWith((ref)=>vault),syncControllerProvider.overrideWith((ref)=>actualSync),
    ],child:MaterialApp(home:Consumer(builder:(context,ref,_)=>Scaffold(
      body:FilledButton(onPressed:()=>showAddMusic(context,ref),child:const Text('Трек')),
    )))));
    await tester.tap(find.text('Трек'));await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).first,'Track');
    await tester.enterText(find.byType(TextFormField).last,'Artist');
    await tester.tap(find.text('Добавить'));await tester.pumpAndSettle();
    expect(actualSync.writes,isEmpty);
    expect(find.text('Track'),findsOneWidget);
    expect(find.text('Artist'),findsOneWidget);
    expect(find.textContaining('Test failure'),findsOneWidget);
    actualSync.fail=false;
    await tester.tap(find.text('Добавить'));await tester.pumpAndSettle();
    expect(actualSync.writes.length,1);
    expect(actualSync.writes.values.single,contains('Artist'));
    expect(find.text('Новый трек · К загрузке'),findsNothing);
    expect(tester.takeException(),isNull);
  });

  testWidgets('music add form cannot write metadata into a replaced profile and retains draft',(tester)async{
    final vault=_Vault()..ready=true..store=EncryptedObjectStore();
    final sync=_Sync(vault);
    await tester.pumpWidget(ProviderScope(overrides:[
      vaultControllerProvider.overrideWith((ref)=>vault),syncControllerProvider.overrideWith((ref)=>sync),
    ],child:MaterialApp(home:Consumer(builder:(context,ref,_)=>Scaffold(
      body:FilledButton(onPressed:()=>showAddMusic(context,ref),child:const Text('Трек')),
    )))));
    await tester.tap(find.text('Трек'));await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).first,'Track');
    await tester.enterText(find.byType(TextFormField).last,'Artist');
    vault.store=EncryptedObjectStore();
    await tester.tap(find.text('Добавить'));await tester.pumpAndSettle();
    expect(sync.writes,isEmpty);
    expect(find.text('Track'),findsOneWidget);
    expect(find.text('Artist'),findsOneWidget);
    expect(tester.takeException(),isNull);
  });
}
