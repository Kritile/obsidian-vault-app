import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pavel_vault/src/app/providers.dart';
import 'package:pavel_vault/src/app/vault_controller.dart';
import 'package:pavel_vault/src/core/vault/vault_models.dart';
import 'package:pavel_vault/src/core/vault/care_check_plan.dart';
import 'package:pavel_vault/src/core/vault/life_hub.dart';
import 'package:pavel_vault/src/features/life_hub/collections_hub_screen.dart';

void main(){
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
