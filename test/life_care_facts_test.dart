import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pavel_vault/src/core/vault/life_hub.dart';
import 'package:pavel_vault/src/features/life_hub/life_care_facts.dart';
LifeEvent event(String label,DateTime date)=>LifeEvent(type:'care',title:'$label · LP-01',path:'LP-01.md',date:date);
void main(){
 test('actual accepted feeding is distinct from offered and refused; future ignored',(){
   final now=DateTime(2026,12,25,12);
   final history=[event('Корм предложен',DateTime(2026,12,24)),
     event('Корм принят',DateTime(2026,12,20)),
     event('Корм принят',DateTime(2026,12,22)),
     event('Корм принят',DateTime(2026,12,29)),
     event('Отказ от корма',DateTime(2026,12,25))];
   expect(lastCareFact(history,'Корм принят',now),DateTime(2026,12,22));
   expect(lastCareFact(history,'Грунт увлажнён',now),isNull);
   expect(compareCareFactsOldest(null,DateTime(2026,12,22)),lessThan(0));
 });
 testWidgets('facts fit narrow Fold, show unknown explicitly, not inferred dates',(tester)async{
   tester.view.devicePixelRatio=1;tester.view.physicalSize=const Size(240,680);
   addTearDown(tester.view.resetDevicePixelRatio);addTearDown(tester.view.resetPhysicalSize);
   await tester.pumpWidget(MaterialApp(home:Scaffold(body:CareQuickFacts(
     section:'arachnids',now:DateTime(2026,12,25),events:[event('Корм принят',DateTime(2026,12,22))],
   ))));
   expect(find.text('Корм: 2026-12-22'),findsOneWidget);
   expect(find.text('Грунт: нет записи'),findsOneWidget);
   expect(tester.takeException(),isNull);
 });
}
