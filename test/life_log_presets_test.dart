import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pavel_vault/src/app/providers.dart';
import 'package:pavel_vault/src/app/report_controller.dart';
import 'package:pavel_vault/src/app/session_controller.dart';
import 'package:pavel_vault/src/app/settings_controller.dart';
import 'package:pavel_vault/src/app/sync_controller.dart';
import 'package:pavel_vault/src/app/vault_controller.dart';
import 'package:pavel_vault/src/core/crypto/credential_store.dart';
import 'package:pavel_vault/src/core/crypto/encrypted_object_store.dart';
import 'package:pavel_vault/src/features/life_hub/life_log_screen.dart';
import 'package:pavel_vault/src/core/vault/life_hub.dart';
import 'package:pavel_vault/src/core/vault/vault_models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pavel_vault/src/features/life_hub/life_log_presets.dart';
class _PresetStore extends EncryptedObjectStore{
  final values=<String,Uint8List>{};
  @override Future<Uint8List?> read(String key)async=>values[key];
  @override Future<void> write(String key,Uint8List bytes)async{values[key]=Uint8List.fromList(bytes);}
  @override Future<void> remove(String key)async{values.remove(key);}
}
void main(){
 test('local presets round trip dynamic and fixed range and ignore malformed items',(){
   final preset=LifeLogPreset(name:'Уход',period:'Период',mode:'events',kind:'care',limit:50,
     range:DateTimeRange(start:DateTime(2026,12,20),end:DateTime(2026,12,24)));
   final decoded=LifeLogPreset.decode(LifeLogPreset.encode([preset]));
   expect(decoded.single.range?.start,DateTime(2026,12,20));
   expect(decoded.single.range?.end,DateTime(2026,12,24));
   expect(decoded.single.limit,50);
   final malformed=Uint8List.fromList(utf8.encode(jsonEncode([
     {'name':'invalid','mode':'events','period':'Период','kind':'care','limit':30,'start':'2026-02-31','end':'2026-03-01'},
     preset.toJson(),preset.toJson(),
   ])));
   expect(LifeLogPreset.decode(malformed).single.name,'Уход');
 });
 testWidgets('preset picker applies exact selected filter on Fold cover width',(tester)async{
   tester.view.devicePixelRatio=1;tester.view.physicalSize=const Size(240,680);
   addTearDown(tester.view.resetDevicePixelRatio);addTearDown(tester.view.resetPhysicalSize);
   (PresetChoice,LifeLogPreset?)? result;
   final sample=LifeLogPreset(name:'Уход за неделю',period:'Неделя',mode:'events',kind:'care',limit:30);
   await tester.pumpWidget(MaterialApp(home:Builder(builder:(context)=>Scaffold(
     body:TextButton(onPressed:()async{
       result=await showLifeLogPresetPicker(context,[sample],kindLabels:{'care':'Уход'});
     },child:const Text('Открыть')),
   ))));
   await tester.tap(find.text('Открыть'));await tester.pumpAndSettle();
   await tester.tap(find.text('Уход за неделю'));await tester.pumpAndSettle();
   expect(result?.$1,PresetChoice.apply);
   expect(result?.$2?.kind,'care');
   expect(tester.takeException(),isNull);
 });
 testWidgets('saving presets writes only the original encrypted profile key',(tester)async{
   tester.view.devicePixelRatio=1;tester.view.physicalSize=const Size(420,860);
   addTearDown(tester.view.resetDevicePixelRatio);addTearDown(tester.view.resetPhysicalSize);
   final old=_PresetStore(),replacement=_PresetStore();
   final vault=VaultController()..ready=true..store=old;
   final credentials=CredentialStore(),sync=SyncController(vault);
   final settings=SettingsController(credentials,vault);
   final session=SessionController(credentials:credentials,vault:vault,sync:sync,
     settings:settings,reports:ReportController(vault))..activeProfileId=localWorkspaceId..initialized=true;
   await tester.pumpWidget(ProviderScope(overrides:[
     vaultControllerProvider.overrideWith((ref)=>vault),
     syncControllerProvider.overrideWith((ref)=>sync),
     sessionControllerProvider.overrideWith((ref)=>session),
   ],child:const MaterialApp(home:LifeLogScreen())));
   await tester.pumpAndSettle();
   Future<void> openName()async{
     final button=find.byTooltip('Сохранённые фильтры');
     await tester.ensureVisible(button);
     await tester.tap(button);await tester.pumpAndSettle();
     await tester.tap(find.text('Сохранить текущий фильтр'));await tester.pumpAndSettle();
   }
   await openName();
   final field=find.descendant(of:find.byType(AlertDialog),matching:find.byType(TextField));
   await tester.enterText(field,'Мой фильтр');
   await tester.tap(find.text('Сохранить'));await tester.pumpAndSettle();
   expect(LifeLogPreset.decode(old.values[lifeLogPresetsKey]).single.name,'Мой фильтр');
   await openName();
   await tester.enterText(field,'Новый фильтр');
   vault.store=replacement;session.activeProfileId='new-profile';
   await tester.tap(find.text('Сохранить'));await tester.pumpAndSettle();
   expect(LifeLogPreset.decode(old.values[lifeLogPresetsKey]).length,1);
   expect(replacement.values[lifeLogPresetsKey],isNull);
   expect(tester.takeException(),isNull);
 });


 testWidgets('collapsing log filters preserves an active search and reopens it',(tester)async{
   tester.view.devicePixelRatio=1;tester.view.physicalSize=const Size(420,860);
   addTearDown(tester.view.resetDevicePixelRatio);addTearDown(tester.view.resetPhysicalSize);
   final vault=VaultController()..ready=true..store=_PresetStore();
   final credentials=CredentialStore(),sync=SyncController(vault);
   final settings=SettingsController(credentials,vault);
   final session=SessionController(credentials:credentials,vault:vault,sync:sync,
     settings:settings,reports:ReportController(vault))..activeProfileId=localWorkspaceId..initialized=true;
   await tester.pumpWidget(ProviderScope(overrides:[
     vaultControllerProvider.overrideWith((ref)=>vault),
     syncControllerProvider.overrideWith((ref)=>sync),
     sessionControllerProvider.overrideWith((ref)=>session),
   ],child:const MaterialApp(home:LifeLogScreen())));
   await tester.pumpAndSettle();
   final search=find.descendant(of:find.byType(SearchBar),matching:find.byType(TextField));
   await tester.enterText(search,'Уход');
   await tester.pumpAndSettle();
   final collapse=find.byTooltip('Свернуть фильтры');
   await tester.ensureVisible(collapse);
   await tester.tap(collapse);await tester.pumpAndSettle();
   expect(find.byType(SearchBar),findsNothing);
   expect(find.text('Поиск активен'),findsOneWidget);
   await tester.tap(find.byTooltip('Развернуть фильтры'));await tester.pumpAndSettle();
   final editable=find.descendant(of:find.byType(SearchBar),matching:find.byType(EditableText));
   expect(tester.widget<EditableText>(editable).controller.text,'Уход');
   expect(tester.takeException(),isNull);
 });

 testWidgets('object history applies an exact local path and resets without editing data',(tester)async{
   tester.view.devicePixelRatio=1;tester.view.physicalSize=const Size(600,1100);
   addTearDown(tester.view.resetDevicePixelRatio);addTearDown(tester.view.resetPhysicalSize);
   const a='Areas/Паукообразные/Животные/A.md';
   const b='Areas/Паукообразные/Животные/AA.md';
   final now=DateTime.now().subtract(const Duration(minutes:10));
   VaultDocument doc(String path,String source)=>VaultDocument(
     path:path,modifiedAt:now,bytes:Uint8List.fromList(utf8.encode(source)));
   var journal='# Care\n\n| Дата | Особь | Событие | Результат | Комментарий |\n| --- | --- | --- | --- | --- |\n';
   journal=appendCareJournal(journal,path:a,id:'LP-01',action:'Наблюдение',at:now);
   journal=appendCareJournal(journal,path:b,id:'LP-02',action:'Наблюдение',at:now);
   final vault=VaultController()..ready=true..store=_PresetStore();
   vault.index.rebuild([
     doc(a,'---\ntype: specimen\nid: LP-01\nspecies: Lasiodora\n---\n# First'),
     doc(b,'---\ntype: specimen\nid: LP-02\nspecies: Lasiodora\n---\n# Second'),
     doc(careJournalPath,journal),
   ]);
   final credentials=CredentialStore(),sync=SyncController(vault);
   final settings=SettingsController(credentials,vault);
   final session=SessionController(credentials:credentials,vault:vault,sync:sync,
     settings:settings,reports:ReportController(vault))..activeProfileId=localWorkspaceId..initialized=true;
   await tester.pumpWidget(ProviderScope(overrides:[
     vaultControllerProvider.overrideWith((ref)=>vault),
     syncControllerProvider.overrideWith((ref)=>sync),
     sessionControllerProvider.overrideWith((ref)=>session),
   ],child:const MaterialApp(home:LifeLogScreen())));
   await tester.pumpAndSettle();
   final event=find.text('Наблюдение · LP-01');
   await tester.ensureVisible(event);await tester.tap(event);await tester.pumpAndSettle();
   final history=find.text('История объекта');
   await tester.tap(history);await tester.pumpAndSettle();
   expect(find.text('Объект: A'),findsOneWidget);
   expect(find.text('Наблюдение · LP-02'),findsNothing);
   expect(find.text('Наблюдение · LP-01'),findsOneWidget);
   final reset=find.byTooltip('Сбросить фильтры');
   await tester.ensureVisible(reset);await tester.tap(reset);await tester.pumpAndSettle();
   expect(find.text('Объект: A'),findsNothing);
   expect(find.text('Наблюдение · LP-02'),findsOneWidget);
   expect(tester.takeException(),isNull);
 });

 testWidgets('compact Fold care rows keep specimen identifier before the action',(tester)async{
   tester.view.devicePixelRatio=1;tester.view.physicalSize=const Size(240,800);
   addTearDown(tester.view.resetDevicePixelRatio);addTearDown(tester.view.resetPhysicalSize);
   const a='Areas/Паукообразные/Животные/A.md';
   final now=DateTime.now().subtract(const Duration(minutes:10));
   VaultDocument doc(String path,String source)=>VaultDocument(
     path:path,modifiedAt:now,bytes:Uint8List.fromList(utf8.encode(source)));
   var journal='# Care\n\n| Дата | Особь | Событие | Результат | Комментарий |\n| --- | --- | --- | --- | --- |\n';
   journal=appendCareJournal(journal,path:a,id:'LP-01',action:'Наблюдение',at:now);
   final vault=VaultController()..ready=true..store=_PresetStore();
   vault.index.rebuild([
     doc(a,'---\ntype: specimen\nid: LP-01\nspecies: Lasiodora\n---\n# First'),
     doc(careJournalPath,journal),
   ]);
   final credentials=CredentialStore(),sync=SyncController(vault);
   final settings=SettingsController(credentials,vault);
   final session=SessionController(credentials:credentials,vault:vault,sync:sync,
     settings:settings,reports:ReportController(vault))..activeProfileId=localWorkspaceId..initialized=true;
   await tester.pumpWidget(ProviderScope(overrides:[
     vaultControllerProvider.overrideWith((ref)=>vault),
     syncControllerProvider.overrideWith((ref)=>sync),
     sessionControllerProvider.overrideWith((ref)=>session),
   ],child:const MaterialApp(home:LifeLogScreen())));
   await tester.pumpAndSettle();
   await tester.tap(find.byTooltip('Действия журнала'));await tester.pumpAndSettle();
   await tester.tap(find.text('Компактный журнал'));await tester.pumpAndSettle();
   final collapse=find.byTooltip('Свернуть фильтры');
   await tester.ensureVisible(collapse);await tester.tap(collapse);await tester.pumpAndSettle();
   expect(find.text('LP-01'),findsOneWidget);
   expect(find.text('Наблюдение'),findsOneWidget);
   expect(tester.takeException(),isNull);
 });
}
