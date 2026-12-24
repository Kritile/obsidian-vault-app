import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pavel_vault/src/app/providers.dart';
import 'package:pavel_vault/src/app/report_controller.dart';
import 'package:pavel_vault/src/app/vault_controller.dart';
import 'package:pavel_vault/src/core/vault/report_layout.dart';
import 'package:pavel_vault/src/features/reports/report_layout_editor_screen.dart';

class _GatedReports extends ReportController{
  _GatedReports():super(VaultController()){
    layout=const ReportLayoutConfig(blocks:[
      ReportBlockDefinition(id:'custom-test',title:'Мой блок',kind:'custom',source:ReportDataSource.daily),
      ReportBlockDefinition(id:'overview',title:'Обзор',kind:'overview'),
    ]);
  }
  final gate=Completer<void>();
  ReportLayoutConfig? submitted;
  @override Future<void> saveLayout(ReportLayoutConfig value,{ReportLayoutRevision? baseRevision})async{
    submitted=value;await gate.future;
  }
}
void main(){
  testWidgets('confirmed layout save closes editor after persistence',(tester)async{
    final reports=_GatedReports();
    await tester.pumpWidget(ProviderScope(overrides:[reportControllerProvider.overrideWith((ref)=>reports)],
      child:MaterialApp(home:Scaffold(body:Builder(builder:(context)=>TextButton(
        onPressed:()=>Navigator.of(context).push(MaterialPageRoute(builder:(_)=>const ReportLayoutEditorScreen())),
        child:const Text('Открыть')))))));
    await tester.tap(find.text('Открыть'));await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Сохранить раскладку'));await tester.pump();
    expect(reports.submitted?.blocks,hasLength(2));
    reports.gate.complete();await tester.pumpAndSettle();
    expect(find.byType(ReportLayoutEditorScreen),findsNothing);
    expect(find.text('Открыть'),findsOneWidget);
    expect(tester.takeException(),isNull);
  });


  testWidgets('layout editor freezes submitted draft during save and retains it after failure',(tester)async{
    await tester.binding.setSurfaceSize(const Size(240,800));
    addTearDown(()=>tester.binding.setSurfaceSize(null));
    final reports=_GatedReports();
    await tester.pumpWidget(ProviderScope(overrides:[reportControllerProvider.overrideWith((ref)=>reports)],
      child:MaterialApp(home:Scaffold(body:Builder(builder:(context)=>TextButton(
        onPressed:()=>Navigator.of(context).push(MaterialPageRoute(builder:(_)=>const ReportLayoutEditorScreen())),
        child:const Text('Открыть')))))));
    await tester.tap(find.text('Открыть'));await tester.pumpAndSettle();
    await tester.tap(find.byType(Switch).first);await tester.pumpAndSettle();
    expect(tester.widget<Switch>(find.byType(Switch).first).value,isFalse);
    await tester.tap(find.byTooltip('Сохранить раскладку'));await tester.pump();
    expect(reports.submitted?.blocks.first.visible,isFalse);
    expect(tester.widgetList<Switch>(find.byType(Switch)).every((item)=>item.onChanged==null),isTrue);
    expect(tester.widget<IconButton>(find.widgetWithIcon(IconButton,Icons.restart_alt)).onPressed,isNull);
    expect(tester.widget<FloatingActionButton>(find.byType(FloatingActionButton)).onPressed,isNull);
    expect(tester.widget<PopupMenuButton<String>>(find.byType(PopupMenuButton<String>)).enabled,isFalse);
    await tester.binding.handlePopRoute();await tester.pump();
    expect(find.byType(ReportLayoutEditorScreen),findsOneWidget);
    reports.gate.completeError(StateError('fixture failure'));await tester.pumpAndSettle();
    expect(find.byType(ReportLayoutEditorScreen),findsOneWidget);
    expect(tester.widget<Switch>(find.byType(Switch).first).value,isFalse);
    expect(tester.widget<Switch>(find.byType(Switch).first).onChanged,isNotNull);
    expect(find.textContaining('Не удалось сохранить раскладку'),findsOneWidget);
    expect(tester.takeException(),isNull);
  });
}
