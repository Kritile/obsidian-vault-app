import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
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
