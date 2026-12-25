import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pavel_vault/src/app/providers.dart';
import 'package:pavel_vault/src/app/sync_controller.dart';
import 'package:pavel_vault/src/app/task_controller.dart';
import 'package:pavel_vault/src/app/vault_controller.dart';
import 'package:pavel_vault/src/core/crypto/encrypted_object_store.dart';
import 'package:pavel_vault/src/core/tasks/task_models.dart';
import 'package:pavel_vault/src/core/tasks/task_notification_service.dart';
import 'package:pavel_vault/src/core/vault/vault_models.dart';
import 'package:pavel_vault/src/features/projects/projects_screen.dart';

class _Notifications implements TaskNotificationScheduler {
  @override
  Future<void> initialize(void Function(String) onOpen)async{}
  @override
  Future<void> reconcile(Iterable<TaskDefinition> tasks)async{}
  @override
  void dispose(){}
}
class _Vault extends VaultController {
  _Vault(){ready=true;store=EncryptedObjectStore();}
  final files=<String,VaultDocument>{};
  final saved=<String>[];
  int revision=0;
  void add(String path,String source){
    files[path]=VaultDocument(path:path,bytes:parser.encode(source),modifiedAt:DateTime(2026,12,24),
      contentHash:'hash-${revision++}');
    index.rebuild(files.values.toList());notifyListeners();
  }
  @override
  Future<VaultDocument?> read(String path)async=>files[path];
  @override
  Future<String?> recordLifeFileEvent({required String type,required String path,String oldPath=''})async=>null;
  @override
  Future<String> saveLocalIfUnchanged(String path,String source,{required String? expectedHash,required EncryptedObjectStore expectedStore})async{
    if(!identical(expectedStore,store)||files[path]?.contentHash!=expectedHash)throw const NoteRevisionChanged();
    saved.add(path);add(path,source);return files[path]!.contentHash!;
  }
}
void main(){
  testWidgets('project card opens a scoped live workspace with search and original note access on Fold',(tester)async{
    final vault=_Vault();
    vault.add('Projects/Alpha/_Project.md','---\ntype: project\nproject: Alpha\nstatus: active\n---\n# Alpha');
    vault.add('Projects/Alpha/One.md','---\ntype: task\nproject: Alpha\nstatus: todo\ncomplete: false\n---\n# Open needle');
    vault.add('Projects/Alpha/Two.md','---\ntype: task\nproject: Alpha\nstatus: done\ncomplete: true\n---\n# Completed other');
    vault.add('Projects/Alpha/Doc.md','---\ntype: project-note\nproject: Alpha\nnote_type: general\n---\n# Material needle');
    vault.add('Projects/Beta/Foreign.md','---\ntype: task\nproject: Beta\n---\n# Foreign needle');
    final sync=SyncController(vault);
    final controller=TaskController(vault,sync,_Notifications());
    await tester.binding.setSurfaceSize(const Size(240,800));
    addTearDown(()=>tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(ProviderScope(overrides:[
      vaultControllerProvider.overrideWith((ref)=>vault),
      syncControllerProvider.overrideWith((ref)=>sync),
      taskControllerProvider.overrideWith((ref)=>controller),
    ],child:const MaterialApp(home:Scaffold(body:ProjectsScreen()))));
    await tester.pumpAndSettle();
    expect(tester.takeException(),isNull,reason:'Project list layout');
    await tester.tap(find.text('Alpha'));await tester.pumpAndSettle();
    expect(tester.takeException(),isNull,reason:'Workspace layout');
    expect(find.text('Рабочее пространство проекта'),findsOneWidget);
    expect(find.byTooltip('Открыть исходную заметку проекта'),findsOneWidget);
    expect(find.textContaining('1 из 2'),findsOneWidget);
    // The IME or landscape can reduce the usable Fold viewport drastically.
    await tester.binding.setSurfaceSize(const Size(240,420));
    await tester.pumpAndSettle();
    expect(tester.takeException(),isNull,reason:'Short workspace viewport');
    await tester.binding.setSurfaceSize(const Size(240,800));
    await tester.pumpAndSettle();
    final search=find.widgetWithText(TextField,'Поиск в проекте');
    await tester.enterText(search,'needle');await tester.pumpAndSettle();
    expect(tester.takeException(),isNull,reason:'Filtered tasks layout');
    expect(find.text('Open needle'),findsOneWidget);
    expect(find.text('Completed other'),findsNothing);
    expect(find.text('Foreign needle'),findsNothing);
    final taskCheckbox=find.descendant(of:find.widgetWithText(ListTile,'Open needle'),matching:find.byType(Checkbox));
    await tester.tap(taskCheckbox);await tester.pumpAndSettle();
    expect(vault.saved,contains('Projects/Alpha/One.md'));
    expect(controller.tasks.singleWhere((task)=>task.note.document.path=='Projects/Alpha/One.md').completed,isTrue);
    final writes=vault.saved.length;
    await tester.tap(find.text('Материалы'));await tester.pumpAndSettle();
    expect(tester.takeException(),isNull,reason:'Filtered materials layout');
    expect(find.text('Material needle'),findsOneWidget);
    expect(find.text('Open needle'),findsNothing);
    vault.add('Archive/Alpha/_Project.md','---\ntype: project\nproject: Alpha\n---\n# Alpha');
    await tester.pumpAndSettle();
    expect(find.textContaining('Несколько проектов с таким именем'),findsOneWidget);
    expect(find.text('Material needle'),findsNothing);
    expect(vault.saved.length,writes);
    expect(tester.takeException(),isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('project task checkboxes enforce dependencies and create recurring next occurrence',(tester)async{
    final vault=_Vault();
    vault.add('Projects/Test/Dependency.md','---\ntype: task\nid: prerequisite\nstatus: todo\ncomplete: false\nproject: Test\n---\n# Prerequisite');
    vault.add('Projects/Test/Recurring.md','---\ntype: task\nid: recurring\nstatus: todo\ncomplete: false\nproject: Test\ndepends_on: [prerequisite]\nrecurrence: FREQ=DAILY\ndue: 2026-12-24\nseries_id: recurring\n---\n# Recurring');
    final sync=SyncController(vault);
    final controller=TaskController(vault,sync,_Notifications());
    await tester.binding.setSurfaceSize(const Size(400,800));
    addTearDown(()=>tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(ProviderScope(overrides:[
      vaultControllerProvider.overrideWith((ref)=>vault),
      syncControllerProvider.overrideWith((ref)=>sync),
      taskControllerProvider.overrideWith((ref)=>controller),
    ],child:const MaterialApp(home:Scaffold(body:ProjectsScreen()))));
    await tester.tap(find.text('Задачи'));await tester.pumpAndSettle();
    Finder checkbox(String title)=>find.descendant(of:find.widgetWithText(ListTile,title),matching:find.byType(Checkbox));
    await tester.tap(checkbox('Recurring'));await tester.pumpAndSettle();
    expect(vault.saved,isEmpty);
    expect(controller.tasks.singleWhere((t)=>t.id=='recurring').completed,isFalse);
    expect(find.textContaining('Не удалось изменить задачу'),findsOneWidget);
    await tester.tap(checkbox('Prerequisite'));await tester.pumpAndSettle();
    await tester.tap(checkbox('Recurring'));await tester.pumpAndSettle();
    expect(controller.tasks.singleWhere((t)=>t.id=='recurring').completed,isTrue);
    final next=controller.tasks.singleWhere((t)=>t.seriesId=='recurring'&&!t.completed);
    expect(next.due,DateTime(2026,12,25));
    expect(tester.takeException(),isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
