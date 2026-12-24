import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pavel_vault/src/core/vault/life_hub.dart';
import 'package:pavel_vault/src/core/vault/music_status_service.dart';
import 'package:pavel_vault/src/features/life_hub/music_status_dialog.dart';
void main(){
  testWidgets('music batch never preselects tracks and can retry a partial result',(tester)async{
    final tracks=[for(final id in ['a','b','c'])MusicTrack(id:id,title:'Track $id',artist:'Artist')];
    final attempts=<List<String>>[];
    await tester.binding.setSurfaceSize(const Size(320,800));
    addTearDown(()=>tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MaterialApp(home:Scaffold(body:Builder(builder:(context)=>FilledButton(
      onPressed:()=>showDialog<int>(context:context,builder:(_)=>MusicBatchStatusEditor(
        tracks:tracks,save:(selected,progress)async{
          final ids=selected.map((t)=>t.id).toList();attempts.add(ids);
          if(attempts.length==1)return MusicBatchResult(completed:[ids.first],remaining:ids.skip(1).toList(),error:'Повторите оставшиеся');
          return MusicBatchResult(completed:ids,remaining:const[]);
        })),child:const Text('Открыть'),
    )))));
    await tester.tap(find.text('Открыть'));await tester.pumpAndSettle();
    expect(tester.widgetList<CheckboxListTile>(find.byType(CheckboxListTile)).every((tile)=>tile.value!=true),isTrue);
    final submit=find.widgetWithText(FilledButton,'Отметить');
    expect(tester.widget<FilledButton>(submit).onPressed,isNull);
    await tester.tap(find.widgetWithText(CheckboxListTile,'Track a'));
    await tester.tap(find.widgetWithText(CheckboxListTile,'Track b'));
    await tester.pumpAndSettle();await tester.tap(submit);await tester.pumpAndSettle();
    expect(attempts.single,['a','b']);
    expect(tester.widget<CheckboxListTile>(find.widgetWithText(CheckboxListTile,'Track a')).onChanged,isNull);
    await tester.tap(find.text('Отметить оставшиеся'));await tester.pumpAndSettle();
    expect(attempts.last,['b']);
    expect(find.byType(MusicBatchStatusEditor),findsNothing);
    expect(tester.takeException(),isNull);
  });
}
