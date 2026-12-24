import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';
import 'package:pavel_vault/src/app/providers.dart';
import 'package:pavel_vault/src/app/sync_controller.dart';
import 'package:pavel_vault/src/app/task_controller.dart';
import 'package:pavel_vault/src/app/vault_controller.dart';
import 'package:pavel_vault/src/core/tasks/task_models.dart';
import 'package:pavel_vault/src/core/tasks/task_notification_service.dart';
import 'package:pavel_vault/src/core/vault/vault_models.dart';
import 'package:pavel_vault/src/features/tasks/tasks_screen.dart';

class _Vault extends VaultController {
  void replace(List<VaultDocument> values) {index.rebuild(values);notifyListeners();}
  VaultDocument project(String path,String name)=>VaultDocument(path:path,
    bytes:parser.encode('---\ntype: project\nproject: $name\n---\n# $name'),
    modifiedAt:DateTime.now());
}
class _Notifications implements TaskNotificationScheduler {
  @override Future<void> initialize(void Function(String) onOpen) async {}
  @override Future<void> reconcile(Iterable<TaskDefinition> tasks) async {}
  @override void dispose(){}
}
Widget _app(_Vault vault) {
  final task=TaskController(vault,SyncController(vault),_Notifications());
  return ProviderScope(overrides:[
    vaultControllerProvider.overrideWith((ref)=>vault),
    taskControllerProvider.overrideWith((ref)=>task),
  ],child:const MaterialApp(home:Scaffold(body:TasksScreen())));
}
void main() {
  setUpAll(()=>initializeDateFormatting('ru'));
  testWidgets('calendar shows both planned days and separate deadlines without duplicates on 240px', (tester) async{
    final vault=_Vault();
    final now=DateTime.now(),today=DateFormat('yyyy-MM-dd').format(now),yesterday=DateFormat('yyyy-MM-dd').format(now.subtract(const Duration(days:1)));
    VaultDocument task(String name,String scheduled,String due)=>VaultDocument(
      path:'Tasks/$name.md',
      bytes:vault.parser.encode('---\ntype: task\nstatus: todo\nscheduled: $scheduled\ndue: $due\n---\n# $name'),
      modifiedAt:now);
    vault.replace([task('Deadline',yesterday,today),task('Same day',today,today)]);
    await tester.binding.setSurfaceSize(const Size(240,800));
    addTearDown(()=>tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(_app(vault));
    tester.widget<SegmentedButton<String>>(find.byType(SegmentedButton<String>)).onSelectionChanged!({'calendar'});
    await tester.pumpAndSettle();
    expect(find.text('Deadline'),findsOneWidget);
    final scrollable=find.ancestor(of:find.text('Deadline'),matching:find.byType(Scrollable)).first;
    await tester.scrollUntilVisible(find.text('Same day'),120,scrollable:scrollable);
    expect(find.text('Same day'),findsOneWidget);
    expect(find.textContaining('Срок:'),findsWidgets);
    expect(find.textContaining('План:'),findsWidgets);
    if(now.day==1){await tester.tap(find.byTooltip('Предыдущий месяц'));await tester.pumpAndSettle();}
    await tester.tap(find.byKey(ValueKey('task-calendar-day:$yesterday')));
    await tester.pumpAndSettle();
    expect(find.text('Deadline'),findsOneWidget);
    expect(find.text('Same day'),findsNothing);
    expect(tester.takeException(),isNull);
  });

  testWidgets('Kanban tolerates duplicate logical project names without duplicate dropdown values', (tester) async {
    final vault=_Vault();
    vault.replace([vault.project('Projects/A/Index.md','Alpha'),vault.project('Projects/Other/Index.md','Alpha')]);
    await tester.binding.setSurfaceSize(const Size(800,900));
    addTearDown(()=>tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(_app(vault));
    await tester.tap(find.text('Kanban'));
    await tester.pumpAndSettle();
    expect(find.text('Запланировано'),findsOneWidget);
    expect(tester.takeException(),isNull);
  });
  testWidgets('Kanban resets selected project when the old workspace project disappears', (tester) async {
    final vault=_Vault();
    vault.replace([vault.project('Projects/A/Index.md','Alpha')]);
    await tester.binding.setSurfaceSize(const Size(800,900));
    addTearDown(()=>tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(_app(vault));
    await tester.tap(find.text('Kanban'));
    await tester.pumpAndSettle();
    vault.replace([vault.project('Projects/B/Index.md','Beta')]);
    await tester.pumpAndSettle();
    expect(find.text('Beta'),findsOneWidget);
    expect(find.text('Alpha'),findsNothing);
    expect(tester.takeException(),isNull);
  });
}
