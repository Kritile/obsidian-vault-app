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
void main(){
  setUpAll(()=>initializeDateFormatting('ru'));
  testWidgets('task date actions expose both existing dates and validation on 240px',(tester)async{
    final vault=VaultController();
    final task=VaultDocument(path:'Tasks/Example.md',bytes:vault.parser.encode('---\ntype: task\nstatus: todo\nscheduled: 2026-12-24\ndue: 2026-12-26\n---\n# Example'),modifiedAt:DateTime(2026));
    vault.index.rebuild([task]);
    final controller=TaskController(vault,SyncController(vault),_Notifications());
    await tester.binding.setSurfaceSize(const Size(240,800));
    addTearDown(()=>tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(ProviderScope(overrides:[
      vaultControllerProvider.overrideWith((ref)=>vault),taskControllerProvider.overrideWith((ref)=>controller),
    ],child:const MaterialApp(home:Scaffold(body:TasksScreen()))));
    await tester.pumpAndSettle();
    final list=find.descendant(of:find.byType(ListView).first,matching:find.byType(Scrollable)).first;
    await tester.scrollUntilVisible(find.text('Все'),180,scrollable:list);
    await tester.tap(find.text('Все'));await tester.pumpAndSettle();
    expect(find.text('Example'),findsOneWidget);
    await tester.tap(find.byTooltip('Действия задачи'));await tester.pumpAndSettle();
    await tester.tap(find.text('План и срок'));await tester.pumpAndSettle();
    final scheduled=find.widgetWithText(TextFormField,'Плановая дата');
    final due=find.widgetWithText(TextFormField,'Срок');
    expect(tester.widget<TextFormField>(scheduled).controller!.text,'2026-12-24');
    expect(tester.widget<TextFormField>(due).controller!.text,'2026-12-26');
    await tester.enterText(due,'2026-02-31');await tester.tap(find.text('Сохранить'));await tester.pumpAndSettle();
    expect(find.text('Введите корректную дату'),findsOneWidget);
    expect(tester.widget<TextFormField>(due).controller!.text,'2026-02-31');
    expect(tester.takeException(),isNull);
  });
}
