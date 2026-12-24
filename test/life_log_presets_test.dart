import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pavel_vault/src/features/life_hub/life_log_presets.dart';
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
}
