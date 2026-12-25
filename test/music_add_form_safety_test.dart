import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pavel_vault/src/app/providers.dart';
import 'package:pavel_vault/src/app/sync_controller.dart';
import 'package:pavel_vault/src/app/vault_controller.dart';
import 'package:pavel_vault/src/core/crypto/encrypted_object_store.dart';
import 'package:pavel_vault/src/core/vault/vault_models.dart';
import 'package:pavel_vault/src/core/vault/life_hub.dart';
import 'package:pavel_vault/src/features/life_hub/music_library_screen.dart';

class _Vault extends VaultController {
  void addTrack(String id,String title,String artist,String album,{bool downloaded=false}){
    final path='$musicFolder/Треки/$id.md';
    final doc=VaultDocument(path:path,bytes:parser.encode(lifeMarkdown({
      'type':'music-track','track_id':id,'title':title,'artist':artist,'album':album,'downloaded':downloaded,
    },title)),modifiedAt:DateTime(2026));
    index.rebuild([...index.documents.where((item)=>item.path!=path),doc]);notifyListeners();
  }
  VoidCallback? beforeRead;
  @override
  Future<VaultDocument?> read(String path)async{
    final callback=beforeRead;beforeRead=null;callback?.call();
    return null;
  }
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
  testWidgets('a match arriving during path lookup requires fresh confirmation at 240px',(tester)async{
    final vault=_Vault()..ready=true..store=EncryptedObjectStore();
    final sync=_Sync(vault);
    await tester.binding.setSurfaceSize(const Size(240,800));
    addTearDown(()=>tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(ProviderScope(overrides:[
      vaultControllerProvider.overrideWith((ref)=>vault),syncControllerProvider.overrideWith((ref)=>sync),
    ],child:MaterialApp(home:Consumer(builder:(context,ref,_)=>Scaffold(
      body:FilledButton(onPressed:()=>showAddMusic(context,ref),child:const Text('Трек')),
    )))));
    await tester.tap(find.text('Трек'));await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextFormField,'Название'),'Track');
    await tester.enterText(find.widgetWithText(TextFormField,'Исполнитель'),'Artist');
    await tester.pumpAndSettle();
    vault.beforeRead=()=>vault.addTrack('during','Track','Artist','Album',downloaded:true);
    final add=find.widgetWithText(FilledButton,'Добавить');
    await tester.tap(add);await tester.pumpAndSettle();
    expect(sync.writes,isEmpty);
    expect(find.textContaining('Список возможных совпадений изменился'),findsOneWidget);
    expect(tester.widget<FilledButton>(add).onPressed,isNull);
    final confirm=find.text('Добавить отдельную версию');
    await tester.ensureVisible(confirm);await tester.pumpAndSettle();
    await tester.tap(confirm);await tester.pumpAndSettle();
    expect(tester.widget<FilledButton>(add).onPressed,isNotNull);
    await tester.tap(add);await tester.pumpAndSettle();
    expect(sync.writes.length,1);
    expect(tester.takeException(),isNull);
  });

  testWidgets('music add detects live duplicate metadata and requires explicit separate-version confirmation',(tester)async{
    final vault=_Vault()..ready=true..store=EncryptedObjectStore();
    final sync=_Sync(vault);
    vault.addTrack('one','Ёлка Song','Test Artist','Album',downloaded:true);
    await tester.pumpWidget(ProviderScope(overrides:[
      vaultControllerProvider.overrideWith((ref)=>vault),syncControllerProvider.overrideWith((ref)=>sync),
    ],child:MaterialApp(home:Consumer(builder:(context,ref,_)=>Scaffold(
      body:FilledButton(onPressed:()=>showAddMusic(context,ref),child:const Text('Трек')),
    )))));
    await tester.tap(find.text('Трек'));await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextFormField,'Название'),'елка  song');
    await tester.enterText(find.widgetWithText(TextFormField,'Исполнитель'),'test artist');
    await tester.pumpAndSettle();
    expect(find.textContaining('Возможное совпадение'),findsOneWidget);
    expect(find.textContaining('Загружено'),findsOneWidget);
    final add=find.widgetWithText(FilledButton,'Добавить');
    expect(tester.widget<FilledButton>(add).onPressed,isNull);
    expect(sync.writes,isEmpty);
    final confirm=find.text('Добавить отдельную версию');
    await tester.ensureVisible(confirm);await tester.tap(confirm);await tester.pumpAndSettle();
    expect(tester.widget<FilledButton>(add).onPressed,isNotNull);
    // A second candidate appears while the dialog is open. The old
    // confirmation does not authorize an expanded set of possible matches.
    vault.addTrack('two','Ёлка Song','Test Artist','',downloaded:false);
    await tester.pumpAndSettle();
    expect(tester.widget<FilledButton>(add).onPressed,isNull);
    await tester.ensureVisible(confirm);await tester.tap(confirm);await tester.pumpAndSettle();
    await tester.tap(add);await tester.pumpAndSettle();
    expect(sync.writes.length,1);
    expect(sync.writes.keys.single,startsWith('$musicFolder/Треки/manual-'));
    expect(find.text('Новый трек · К загрузке'),findsNothing);
    expect(tester.takeException(),isNull);
  });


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
