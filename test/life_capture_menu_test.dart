import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pavel_vault/src/core/cache/storage_models.dart';
import 'package:pavel_vault/src/features/life_hub/life_capture_menu.dart';

void main(){
  for(final size in [const Size(240,680),const Size(420,820),const Size(1000,720)]){
    testWidgets('capture menu selects direct care at width ${size.width}',(tester)async{
      tester.view.devicePixelRatio=1;
      tester.view.physicalSize=size;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      String? selected;
      await tester.pumpWidget(MaterialApp(home:Builder(builder:(context)=>Scaffold(
        body:TextButton(onPressed:()async{
          selected=await showLifeCaptureMenu(context,motion:MotionPreference.minimal);
        },child:const Text('Запись')),
      ))));
      await tester.tap(find.text('Запись'));await tester.pumpAndSettle();
      final target=find.byKey(const ValueKey('capture-care:arachnids'));
      await tester.ensureVisible(target);await tester.tap(target);
      await tester.pumpAndSettle();
      expect(selected,'care:arachnids');
      expect(tester.takeException(),isNull);
    });
  }
}
