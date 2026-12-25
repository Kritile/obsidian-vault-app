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
class _PriorityTasks extends TaskController {
  _PriorityTasks(this.vault):super(vault,SyncController(vault),_Notifications());
  final _Vault vault;
  final changes=<String>[];
  @override
  Future<void> setPriority(TaskDefinition task,String priority)async {
    changes.add('${task.id}:$priority');
    vault.replace(tasks.map((item)=>item.id==task.id
      ? VaultDocument(path:item.path,bytes:vault.parser.encode(vault.parser.updateFrontmatter(item.note.document.text,['priority'],priority)),modifiedAt:DateTime.now())
      : item.note.document).toList());
    notifyListeners();
  }
}
Widget _app(_Vault vault,{TaskController? controller}) {
  final task=controller??TaskController(vault,SyncController(vault),_Notifications());
  return ProviderScope(overrides:[
    vaultControllerProvider.overrideWith((ref)=>vault),
    taskControllerProvider.overrideWith((ref)=>task),
  ],child:const MaterialApp(home:Scaffold(body:TasksScreen())));
}
void main() {
  setUpAll(()=>initializeDateFormatting('ru'));
  testWidgets('task search and project facets scroll with results on a short Fold viewport',(tester)async{
    final vault=_Vault();
    vault.replace([VaultDocument(path:'Tasks/Sample.md',
      bytes:vault.parser.encode('---\ntype: task\nid: sample\nstatus: todo\npriority: high\n---\n# Sample'),
      modifiedAt:DateTime.now())]);
    await tester.binding.setSurfaceSize(const Size(240,420));
    addTearDown(()=>tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(_app(vault));await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Поиск задач'));await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField),'Sample');await tester.pumpAndSettle();
    expect(find.text('Найдено: 1'),findsOneWidget);
    expect(tester.takeException(),isNull);
    final list=find.byType(CustomScrollView).first;
    final card=find.widgetWithText(ListTile,'Sample');
    for(var i=0;i<5&&card.hitTestable().evaluate().isEmpty;i++){
      await tester.drag(list,const Offset(0,-150));await tester.pumpAndSettle();
    }
    expect(card.hitTestable(),findsOneWidget);
    // Opening/closing the search affordance returns to the actual filter.
    await tester.tap(find.byTooltip('Закрыть поиск задач'));await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Поиск задач'));await tester.pumpAndSettle();
    expect(find.byType(TextField).hitTestable(),findsOneWidget);
    expect(tester.takeException(),isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
  testWidgets('project chips combine exact source association and search with no inferred checkbox project',(tester)async{
    final vault=_Vault();
    VaultDocument note(String path,String content)=>VaultDocument(
      path:path,bytes:vault.parser.encode(content),modifiedAt:DateTime.now());
    vault.replace([
      vault.project('Projects/Alpha/Index.md','Alpha'),
      note('Tasks/AlphaOne.md','---\ntype: task\nid: a\nstatus: todo\nproject: Alpha\npriority: high\n---\n# Alpha work'),
      note('Tasks/AlphabetOne.md','---\ntype: task\nid: b\nstatus: todo\nproject: Alphabet\npriority: high\n---\n# Alphabet work'),
      note('Projects/Alpha/Unassigned.md','---\ntype: task\nid: c\nstatus: todo\npriority: low\n---\n# Unassigned work'),
      note('Notes/Source.md','# Source\n- [ ] Embedded item'),
    ]);
    await tester.binding.setSurfaceSize(const Size(240,900));
    addTearDown(()=>tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(_app(vault));await tester.pumpAndSettle();
    final all=find.widgetWithText(ChoiceChip,'Все');
    for(var i=0;i<5&&all.hitTestable().evaluate().isEmpty;i++){
      await tester.drag(find.byType(ListView).first,const Offset(-180,0));await tester.pumpAndSettle();
    }
    await tester.tap(all.hitTestable());await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Поиск задач'));await tester.pumpAndSettle();
    final alpha=find.byKey(const ValueKey('task-project:Alpha'));
    await tester.ensureVisible(alpha);await tester.tap(alpha);await tester.pumpAndSettle();
    expect(find.text('Alpha work'),findsOneWidget);
    expect(find.text('Alphabet work'),findsNothing);
    expect(find.text('Unassigned work'),findsNothing);
    await tester.enterText(find.byType(TextField),'not found');await tester.pumpAndSettle();
    expect(find.text('Alpha work'),findsNothing);
    await tester.tap(find.byTooltip('Очистить поиск задач'));await tester.pumpAndSettle();
    expect(find.text('Alpha work'),findsOneWidget);
    final none=find.byKey(const ValueKey('task-project-unassigned'));
    await tester.ensureVisible(none);await tester.tap(none);await tester.pumpAndSettle();
    expect(find.text('Unassigned work'),findsOneWidget);
    expect(find.text('Alpha work'),findsNothing);
    final allProjects=find.byKey(const ValueKey('task-project-all'));
    await tester.ensureVisible(allProjects);await tester.tap(allProjects);await tester.pumpAndSettle();
    expect(find.text('Alpha work'),findsOneWidget);
    expect(find.text('Alphabet work'),findsOneWidget);
    expect(tester.takeException(),isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
  testWidgets('changes priority from list action and filters tasks without network', (tester) async {
    final vault=_Vault();
    VaultDocument task(String id,String priority)=>VaultDocument(
      path:'Tasks/$id.md',
      bytes:vault.parser.encode('---\ntype: task\nid: $id\nstatus: todo\npriority: $priority\n---\n# $id'),
      modifiedAt:DateTime.now());
    vault.replace([task('First','medium'),task('Second','low')]);
    final controller=_PriorityTasks(vault);
    await tester.binding.setSurfaceSize(const Size(800,900));
    addTearDown(()=>tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(_app(vault,controller:controller));await tester.pumpAndSettle();
    final tile=find.widgetWithText(ListTile,'First');
    await tester.tap(find.descendant(of:tile,matching:find.byTooltip('Действия задачи')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Приоритет: высокий'));await tester.pumpAndSettle();
    expect(controller.changes,['First:high']);
    expect(find.textContaining('Приоритет: высокий'),findsOneWidget);
    await tester.tap(find.byTooltip('Поиск задач'));await tester.pumpAndSettle();
    await tester.tap(find.text('Все приоритеты'));await tester.pumpAndSettle();
    await tester.tap(find.text('Высокий').last);await tester.pumpAndSettle();
    expect(find.text('First'),findsOneWidget);
    expect(find.text('Second'),findsNothing);
    expect(tester.takeException(),isNull);
  });
  testWidgets('offline task search respects selected view and searches checkbox source', (tester) async {
    final vault=_Vault();
    VaultDocument note(String path,String content)=>VaultDocument(
      path:path,bytes:vault.parser.encode(content),modifiedAt:DateTime.now());
    vault.replace([
      note('Tasks/InboxOne.md','---\ntype: task\nstatus: todo\n---\n# Проверить насос\n'),
      note('Tasks/InboxTwo.md','---\ntype: task\nstatus: todo\n---\n# Заменить фильтр\n'),
      note('Projects/Alpha/Task.md','---\ntype: task\nstatus: todo\nproject: Alpha\n---\n# Промыть насос\n'),
      note('Notes/Мастерская.md','# Мастерская\n- [ ] Купить винты\n- [x] Закрытая задача'),
    ]);
    await tester.binding.setSurfaceSize(const Size(800,900));
    addTearDown(()=>tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(_app(vault));
    expect(find.text('Проверить насос'),findsOneWidget);
    await tester.tap(find.byTooltip('Поиск задач'));await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField),'НАСОС');await tester.pumpAndSettle();
    expect(find.text('Проверить насос'),findsOneWidget);
    expect(find.text('Заменить фильтр'),findsNothing);
    expect(find.text('Промыть насос'),findsNothing);
    await tester.enterText(find.byType(TextField),'мастерская винты');await tester.pumpAndSettle();
    expect(find.text('Купить винты'),findsOneWidget);
    expect(find.text('Закрытая задача'),findsNothing);
    expect(find.text('Проверить насос'),findsNothing);
    await tester.tap(find.text('Все'));await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField),'alpha насос');await tester.pumpAndSettle();
    expect(find.text('Промыть насос'),findsOneWidget);
    expect(find.text('Проверить насос'),findsNothing);
    await tester.tap(find.byTooltip('Очистить поиск задач'));await tester.pumpAndSettle();
    expect(find.text('Промыть насос'),findsOneWidget);
    expect(find.text('Проверить насос'),findsOneWidget);
    expect(tester.takeException(),isNull);
  });
  testWidgets('task search can be opened and cleared at Fold width', (tester) async {
    final vault=_Vault();
    vault.replace([VaultDocument(path:'Tasks/Example.md',
      bytes:vault.parser.encode('---\ntype: task\nstatus: todo\n---\n# Example'),
      modifiedAt:DateTime.now())]);
    await tester.binding.setSurfaceSize(const Size(240,800));
    addTearDown(()=>tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(_app(vault));
    await tester.tap(find.byTooltip('Поиск задач'));await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField),'not found');await tester.pumpAndSettle();
    expect(find.text('По запросу ничего не найдено'),findsOneWidget);
    expect(find.text('Example'),findsNothing);
    await tester.tap(find.byTooltip('Очистить поиск задач'));await tester.pumpAndSettle();
    expect(find.text('Example'),findsOneWidget);
    expect(tester.takeException(),isNull);
  });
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
