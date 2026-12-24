import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pavel_vault/src/app/providers.dart';
import 'package:pavel_vault/src/app/vault_controller.dart';
import 'package:pavel_vault/src/core/vault/vault_models.dart';
import 'package:pavel_vault/src/features/life_hub/collections_hub_screen.dart';

void main(){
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
