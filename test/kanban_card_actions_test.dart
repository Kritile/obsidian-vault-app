import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:pavel_vault/src/app/providers.dart';
import 'package:pavel_vault/src/app/sync_controller.dart';
import 'package:pavel_vault/src/app/task_controller.dart';
import 'package:pavel_vault/src/app/vault_controller.dart';
import 'package:pavel_vault/src/core/tasks/task_models.dart';
import 'package:pavel_vault/src/core/tasks/task_notification_service.dart';
import 'package:pavel_vault/src/core/vault/vault_models.dart';
import 'package:pavel_vault/src/features/tasks/tasks_screen.dart';

class _Notifications implements TaskNotificationScheduler{
  @override Future<void> initialize(void Function(String) onOpen)async{}
  @override Future<void> reconcile(Iterable<TaskDefinition> tasks)async{}
  @override void dispose(){}
}
class _Tasks extends TaskController{
  _Tasks(VaultController vault):super(vault,SyncController(vault),_Notifications());
  final changes=<String>[];
  @override Future<void> setStatusId(TaskDefinition task,String status,{bool force=false})async{changes.add('$status:${task.id}');}
}
void main(){
  setUpAll(()=>initializeDateFormatting('ru'));
  testWidgets('Kanban card can change status without dragging across columns on 240px',(tester)async{
    final vault=VaultController();
    VaultDocument doc(String path,String source)=>VaultDocument(path:path,bytes:vault.parser.encode(source),modifiedAt:DateTime(2026));
    vault.index.rebuild([
      doc('Projects/Alpha/Index.md','---\ntype: project\nproject: Alpha\n---\n# Alpha'),
      doc('Projects/Alpha/Task.md','---\ntype: task\nid: a\nproject: Alpha\nstatus: todo\n---\n# Task'),
    ]);
    final tasks=_Tasks(vault);
    await tester.binding.setSurfaceSize(const Size(240,800));
    addTearDown(()=>tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(ProviderScope(overrides:[
      vaultControllerProvider.overrideWith((ref)=>vault),taskControllerProvider.overrideWith((ref)=>tasks),
    ],child:const MaterialApp(home:Scaffold(body:TasksScreen()))));
    await tester.pumpAndSettle();
    tester.widget<SegmentedButton<String>>(find.byType(SegmentedButton<String>)).onSelectionChanged!({'kanban'});
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Изменить статус Kanban'));await tester.pumpAndSettle();
    await tester.tap(find.text('В работе').last);await tester.pumpAndSettle();
    expect(tasks.changes,['in-progress:a']);
    expect(tester.takeException(),isNull);
  });
}
