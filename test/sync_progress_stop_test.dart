import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pavel_vault/src/core/sync/sync_models.dart';
import 'package:pavel_vault/src/shared/sync_progress_overlay.dart';
void main(){
  testWidgets('empty vault progress 0/0 has no null fraction crash',(tester)async{
    await tester.binding.setSurfaceSize(const Size(240,800));
    addTearDown(()=>tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(const MaterialApp(home:Scaffold(body:SyncProgressOverlay(
      progress:SyncProgress(message:'Сохранение состояния',completed:0,total:0)))));
    expect(find.textContaining('Нет файлов'),findsOneWidget);
    expect(tester.takeException(),isNull);
  });
  testWidgets('sync overlay offers stop only for full sync and disables repeated request',(tester)async{
    var stopped=0;
    Widget app({VoidCallback? stop,bool stopping=false})=>MaterialApp(home:Scaffold(body:SyncProgressOverlay(
      progress:const SyncProgress(message:'Checking',completed:1,total:8),onStop:stop,stopping:stopping)));
    await tester.binding.setSurfaceSize(const Size(320,800));
    addTearDown(()=>tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(app());expect(find.text('Остановить после файла'),findsNothing);
    await tester.pumpWidget(app(stop:()=>stopped++));
    await tester.tap(find.text('Остановить после файла'));expect(stopped,1);
    await tester.pumpWidget(app(stop:()=>stopped++,stopping:true));
    final button=find.widgetWithText(OutlinedButton,'Остановка…');
    expect(tester.widget<OutlinedButton>(button).onPressed,isNull);
    expect(tester.takeException(),isNull);
  });
}
