import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';
import 'package:pavel_vault/src/app/providers.dart';
import 'package:pavel_vault/src/app/vault_controller.dart';
import 'package:pavel_vault/src/core/vault/vault_models.dart';
import 'package:pavel_vault/src/features/dashboard/dashboard_screen.dart';

void main(){
  setUpAll(()=>initializeDateFormatting('ru'));
  final today=DateTime.now();
  final iso=DateFormat('yyyy-MM-dd');
  VaultDocument doc(String path,String type,DateTime day,String extra)=>VaultDocument(
    path:path,modifiedAt:day,bytes:Uint8List.fromList(utf8.encode(
      '---\ntype: $type\ndate: ${iso.format(day)}\n$extra\n---\n# $path\n')));
  Future<void> show(WidgetTester tester,List<VaultDocument> docs)async{
    final vault=VaultController();
    vault.index.rebuild(docs);
    await tester.pumpWidget(ProviderScope(overrides:[
      vaultControllerProvider.overrideWith((ref)=>vault),
    ],child:const MaterialApp(home:Scaffold(body:DashboardScreen()))));
    await tester.pumpAndSettle();
  }
  testWidgets('dashboard excludes future trainings and archived active projects',(tester)async{
    await tester.binding.setSurfaceSize(const Size(240,800));
    addTearDown(()=>tester.binding.setSurfaceSize(null));
    await show(tester,[
      doc('Projects/Closed.md','project',today,'status: active\narchived: true'),
      doc('Projects/Open.md','project',today,'status: active'),
      doc('Training/Actual.md','training-log',today,'metrics:\n  duration: 30'),
      doc('Training/Future.md','training-log',today.add(const Duration(days:2)),'metrics:\n  duration: 999'),
    ]);
    final projectLabel=find.text('Активные проекты');
    await tester.scrollUntilVisible(projectLabel,200);
    expect(find.descendant(of:find.ancestor(of:projectLabel,matching:find.byType(Card)),matching:find.text('1')),findsOneWidget);
    final trainingLabel=find.text('Тренировки');
    await tester.scrollUntilVisible(trainingLabel,200);
    expect(find.descendant(of:find.ancestor(of:trainingLabel,matching:find.byType(Card)),matching:find.text('1')),findsOneWidget);
    expect(tester.takeException(),isNull);
  });
  testWidgets('scheduled task displays the planning date rather than no deadline',(tester)async{
    final scheduled=today.add(const Duration(days:1));
    await show(tester,[doc('Tasks/Plan.md','task',today,'scheduled: ${iso.format(scheduled)}')]);
    await tester.scrollUntilVisible(find.text('Ближайшие задачи'),200);
    expect(find.text('План: ${DateFormat('d MMM','ru').format(scheduled)}'),findsOneWidget);
    expect(tester.takeException(),isNull);
  });
}
