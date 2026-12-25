import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pavel_vault/src/app/providers.dart';
import 'package:pavel_vault/src/app/report_controller.dart';
import 'package:pavel_vault/src/app/session_controller.dart';
import 'package:pavel_vault/src/app/settings_controller.dart';
import 'package:pavel_vault/src/app/sync_controller.dart';
import 'package:pavel_vault/src/core/crypto/credential_store.dart';
import 'package:pavel_vault/src/core/crypto/encrypted_object_store.dart';
import 'package:pavel_vault/src/features/life_hub/care_schedule_screen.dart';
import 'package:pavel_vault/src/features/life_hub/care_batch_dialog.dart';
import 'package:pavel_vault/src/features/life_hub/care_check_dialog.dart';
import 'package:pavel_vault/src/app/vault_controller.dart';
import 'package:pavel_vault/src/core/vault/vault_models.dart';
import 'package:pavel_vault/src/core/vault/care_check_plan.dart';
import 'package:pavel_vault/src/core/vault/life_hub.dart';
import 'package:pavel_vault/src/features/life_hub/collections_hub_screen.dart';

void main(){
 testWidgets('scheduled care opens the exact action editor and cancel records nothing',(tester)async{
   final vault=VaultController()..ready=true..store=EncryptedObjectStore();
   final now=DateTime.now();
   const path='Areas/Паукообразные/Животные/A.md';
   final plan=CareCheckPlan(section:'arachnids',targetPath:path,action:'Вода проверена',
     intervalDays:7,firstCheck:lifeDay(now));
   VaultDocument doc(String path,String content)=>VaultDocument(
     path:path,bytes:vault.parser.encode(content),modifiedAt:now);
   vault.index.rebuild([doc(path,'---\ntype: specimen\nid: A\n---\n# Паук A'),
     doc(await carePlanPath(plan),serializeCareCheckPlan(plan))]);
   final credentials=CredentialStore(),sync=SyncController(vault);
   final settings=SettingsController(credentials,vault);
   final session=SessionController(credentials:credentials,vault:vault,sync:sync,
     settings:settings,reports:ReportController(vault))..activeProfileId=localWorkspaceId..initialized=true;
   await tester.pumpWidget(ProviderScope(overrides:[
     vaultControllerProvider.overrideWith((ref)=>vault),
     syncControllerProvider.overrideWith((ref)=>sync),
     sessionControllerProvider.overrideWith((ref)=>session),
   ],child:const MaterialApp(home:CareScheduleScreen())));
   await tester.pumpAndSettle();
   await tester.tap(find.byTooltip('Записать уход'));await tester.pumpAndSettle();
   final editor=tester.widget<CollectionActionEditor>(find.byType(CollectionActionEditor));
   expect(editor.action,'Вода проверена');
   expect(editor.title,'Паук A');
   await tester.tap(find.text('Отмена'));await tester.pumpAndSettle();
   expect(find.byType(CollectionActionEditor),findsNothing);
   expect(vault.index.byPath(careJournalPath),isNull);
   expect(vault.index.notes.length,2);
   await tester.tap(find.byTooltip('Изменить план'));await tester.pumpAndSettle();
   final planEditor=tester.widget<CareCheckPlanEditor>(find.byType(CareCheckPlanEditor));
   expect(planEditor.action,'Вода проверена');
   expect(planEditor.existing?.intervalDays,7);
   await tester.tap(find.text('Отмена'));await tester.pumpAndSettle();
   expect(find.byType(CareCheckPlanEditor),findsNothing);
   expect(vault.index.notes.length,2);
   expect(tester.takeException(),isNull);
 });
 testWidgets('combined care schedule shows only explicit due plans across both collections on narrow screen',(tester)async{
   await tester.binding.setSurfaceSize(const Size(240,800));
   addTearDown(()=>tester.binding.setSurfaceSize(null));
   final vault=VaultController();
   final now=DateTime.now();
   const spider='Areas/Паукообразные/Животные/A.md',plant='Areas/Растения/Monstera.md',unplanned='Areas/Растения/NoPlan.md';
   VaultDocument doc(String path,String content)=>VaultDocument(
     path:path,bytes:vault.parser.encode(content),modifiedAt:now);
   final a=CareCheckPlan(section:'arachnids',targetPath:spider,action:'Вода проверена',
     intervalDays:7,firstCheck:lifeDay(DateTime(now.year,now.month,now.day-1)));
   final b=CareCheckPlan(section:'plants',targetPath:plant,action:'Полил',
     intervalDays:5,firstCheck:lifeDay(now));
   vault.index.rebuild([
     doc(spider,'---\ntype: specimen\nid: A\n---\n# Паук A'),
     doc(plant,'---\ntype: plant\n---\n# Monstera'),
     doc(unplanned,'---\ntype: plant\n---\n# Без плана'),
     doc(await carePlanPath(a),serializeCareCheckPlan(a)),
     doc(await carePlanPath(b),serializeCareCheckPlan(b)),
   ]);
   await tester.pumpWidget(ProviderScope(overrides:[
     vaultControllerProvider.overrideWith((ref)=>vault),
   ],child:const MaterialApp(home:CollectionsHubScreen())));
   await tester.pumpAndSettle();
   await tester.tap(find.text('График ухода'));await tester.pumpAndSettle();
   expect(find.text('К проверке: 2'),findsOneWidget);
   expect(find.textContaining('Паук A'),findsOneWidget);
   expect(find.text('Monstera'),findsOneWidget);
   expect(find.text('Без плана'),findsNothing);
   expect(find.textContaining('Просрочено:'),findsOneWidget);
   expect(find.text('К проверке сегодня'),findsOneWidget);
   await tester.tap(find.text('Все разделы'));await tester.pumpAndSettle();
   await tester.tap(find.text('Растения').last);await tester.pumpAndSettle();
   expect(find.textContaining('Паук A'),findsNothing);
   expect(find.text('Monstera'),findsOneWidget);
   expect(tester.takeException(),isNull);
 });
 testWidgets('collection hub searches section names and hides genuinely empty collections',(tester)async{
   tester.view.devicePixelRatio=1;tester.view.physicalSize=const Size(240,720);
   addTearDown(tester.view.resetDevicePixelRatio);addTearDown(tester.view.resetPhysicalSize);
   final vault=VaultController();
   vault.index.rebuild([VaultDocument(path:'Areas/Растения/Monstera.md',
     bytes:vault.parser.encode('---\nstatus: growing\n---\n# Monstera'),modifiedAt:DateTime.utc(2026,12,24))]);
   await tester.pumpWidget(ProviderScope(overrides:[
     vaultControllerProvider.overrideWith((ref)=>vault),
   ],child:const MaterialApp(home:CollectionsHubScreen())));
   await tester.pumpAndSettle();
   await tester.enterText(find.byType(SearchBar),'растения');
   await tester.pumpAndSettle();
   expect(find.text('Растения'),findsOneWidget);
   expect(find.text('Паукообразные'),findsNothing);
   await tester.enterText(find.byType(SearchBar),'музыка');
   await tester.pumpAndSettle();
   expect(find.text('Музыка'),findsOneWidget);
   await tester.tap(find.text('Только заполненные'));
   await tester.pumpAndSettle();
   expect(find.text('Нет подходящих разделов'),findsOneWidget);
   expect(tester.takeException(),isNull);
 });
}
