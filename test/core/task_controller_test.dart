import 'dart:io';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:pavel_vault/src/app/sync_controller.dart';
import 'package:pavel_vault/src/app/task_controller.dart';
import 'package:pavel_vault/src/app/vault_controller.dart';
import 'package:pavel_vault/src/core/crypto/encrypted_object_store.dart';
import 'package:pavel_vault/src/core/markdown/obsidian_parser.dart';
import 'package:pavel_vault/src/core/tasks/task_models.dart';
import 'package:pavel_vault/src/core/tasks/task_notification_service.dart';
import 'package:pavel_vault/src/core/vault/vault_models.dart';
import 'package:pavel_vault/src/core/vault/life_hub.dart';
import 'package:timezone/timezone.dart' as tz;

class _BoundarySync extends SyncController {
  _BoundarySync(this.vault):super(vault);
  final VaultController vault;
  bool raceEdit=false,raceCreate=false;
  Future<void> _race(String path)async{
    if(raceEdit){
      raceEdit=false;
      final doc=(await vault.read(path))!;
      await vault.saveLocal(path,'${doc.text}\nConcurrent paragraph');
    }
    if(raceCreate){
      raceCreate=false;
      await vault.saveLocal(path,_task(id:'other',title:'Other task'));
    }
  }
  @override
  Future<void> saveNote(String path,String source)async{
    await _race(path);await super.saveNote(path,source);
  }
  @override
  Future<String> saveEditedNote(String path,String source,{
    required String expectedHash,required EncryptedObjectStore expectedStore,
  })async{
    await _race(path);
    return super.saveEditedNote(path,source,expectedHash:expectedHash,expectedStore:expectedStore);
  }
  @override
  Future<String> saveEditedNoteQueued(String path,String source,{
    required String expectedHash,required EncryptedObjectStore expectedStore,
  })async{
    await _race(path);
    return super.saveEditedNoteQueued(path,source,expectedHash:expectedHash,expectedStore:expectedStore);
  }
  @override
  Future<String> saveNewNoteQueued(String path,String source,{required EncryptedObjectStore expectedStore})async{
    await _race(path);
    return super.saveNewNoteQueued(path,source,expectedStore:expectedStore);
  }
  @override
  Future<String> saveNewNoteIfAbsent(String path,String source,{required EncryptedObjectStore expectedStore})async{
    await _race(path);
    return super.saveNewNoteIfAbsent(path,source,expectedStore:expectedStore);
  }
}
Future<({VaultController vault,_BoundarySync sync,TaskController controller})> _boundaryFixture()async{
  final root=await Directory.systemTemp.createTemp('vellum-task-boundary-');
  final vault=VaultController();
  await vault.initializeStoreForTesting(EncryptedObjectStore(rootDirectory:root));
  final sync=_BoundarySync(vault);
  final controller=TaskController(vault,sync,_FakeNotifications());
  addTearDown(()async{await sync.close();controller.dispose();sync.dispose();vault.dispose();await root.delete(recursive:true);});
  return(vault:vault,sync:sync,controller:controller);
}

void main() {
  test('changing priority preserves unrelated edits and refuses stale or racing priority changes',()async {
    final f=await _boundaryFixture();
    const path='Tasks/Priority.md';
    await f.vault.saveLocal(path,_task(id:'priority',title:'Priority'));
    final original=f.controller.tasks.single;
    await f.vault.saveLocal(path,"${_task(id:'priority',title:'Priority')}\nNewer body");
    await (f.controller as dynamic).setPriority(original,'high');
    final high=f.controller.tasks.single;
    expect(high.priority,'high');
    expect(high.note.document.text,contains('Newer body'));
    await expectLater((f.controller as dynamic).setPriority(original,'low'),throwsStateError);
    expect(f.controller.tasks.single.priority,'high');
    f.sync.raceEdit=true;
    await expectLater((f.controller as dynamic).setPriority(high,'low'),throwsA(isA<NoteRevisionChanged>()));
    expect(f.controller.tasks.single.priority,'high');
    expect(f.controller.tasks.single.note.document.text,contains('Concurrent paragraph'));
    await (f.controller as dynamic).setPriority(f.controller.tasks.single,'low');
    expect(f.controller.tasks.single.priority,'low');
    await expectLater((f.controller as dynamic).setPriority(f.controller.tasks.single,'unsupported'),throwsArgumentError);
    expect(f.controller.tasks.single.priority,'low');
  });
  test('changing due alone preserves a newer plan and changing both saves one revision',()async{
    final f=await _boundaryFixture();
    const path='Tasks/Dates.md';
    await f.vault.saveLocal(path,_task(id:'dates',title:'Dates',due:'2026-12-25',scheduled:'2026-12-24'));
    final stale=f.controller.tasks.single;
    await f.vault.saveLocal(path,"${_task(id:'dates',title:'Dates',due:'2026-12-25',scheduled:'2026-12-23')}\nNewer body");
    await f.controller.setSchedule(stale,due:DateTime(2026,12,26),scheduled:stale.scheduled);
    final latest=f.controller.tasks.single;
    expect(latest.due,DateTime(2026,12,26));
    expect(latest.scheduled,DateTime(2026,12,23));
    expect(latest.note.document.text,contains('Newer body'));
    f.sync.raceEdit=true;
    await expectLater(f.controller.setSchedule(latest,due:DateTime(2026,12,27),scheduled:DateTime(2026,12,24)),throwsA(isA<NoteRevisionChanged>()));
    expect(f.controller.tasks.single.due,DateTime(2026,12,26));
    expect(f.controller.tasks.single.scheduled,DateTime(2026,12,23));
    await f.controller.setSchedule(f.controller.tasks.single,due:null,scheduled:DateTime(2026,12,24));
    expect(f.controller.tasks.single.due,isNull);
    expect(f.controller.tasks.single.scheduled,DateTime(2026,12,24));
  });

  test('Today and Week include deadlines even when the planned date is earlier',()async{
    final f=await _boundaryFixture();
    await f.vault.saveLocal('Tasks/Deadline.md',_task(id:'deadline',title:'Deadline',scheduled:'2026-12-20',due:'2026-12-24'));
    final now=DateTime(2026,12,24);
    expect(f.controller.select(TaskView.today,now:now).single.id,'deadline');
    expect(f.controller.select(TaskView.week,now:now).single.id,'deadline');
  });

  test('stale due-date form never overwrites a newer remote deadline',()async{
    final f=await _boundaryFixture();
    const path='Tasks/Date.md';
    await f.vault.saveLocal(path,_task(id:'date',title:'Date',due:'2026-12-25'));
    final stale=f.controller.tasks.single;
    await f.vault.saveLocal(path,_task(id:'date',title:'Date',due:'2026-12-26'));
    await expectLater(f.controller.setDate(stale,DateTime(2026,12,27)),throwsStateError);
    expect(f.controller.tasks.single.due,DateTime(2026,12,26));
  });


  test('Life Log preserves actual task completion and reopen transitions without repeating no-op clicks',()async{
    final f=await _boundaryFixture();
    await f.vault.saveLocal('Tasks/Lifecycle.md',_task(id:'life',title:'Lifecycle'));
    await f.controller.setComplete(f.controller.tasks.single,true);
    await f.controller.setComplete(f.controller.tasks.single,true);
    await f.controller.setStatusId(f.controller.tasks.single,'todo');
    await f.controller.setStatusId(f.controller.tasks.single,'in-progress');
    await f.controller.setComplete(f.controller.tasks.single,true);
    final events=lifeHistory(f.vault.index.notes).where((e)=>e.path=='Tasks/Lifecycle.md').toList();
    expect(events.where((e)=>e.title.startsWith('Завершена задача')).length,2);
    expect(events.where((e)=>e.title.startsWith('Возобновлена задача')).length,1);
    expect(events.every((e)=>e.hasTime),isTrue);
    expect(f.controller.tasks.single.note.frontmatter['completed_at'],isNotNull);
  });

  test('task status mutation refuses a newer edit at the actual save boundary',()async{
    final f=await _boundaryFixture();
    await f.vault.saveLocal('Tasks/Task.md',_task(id:'task',title:'Task'));
    final task=f.controller.tasks.single;
    f.sync.raceEdit=true;
    await expectLater(f.controller.setStatusId(task,'in-progress'),throwsA(isA<NoteRevisionChanged>()));
    expect((await f.vault.read(task.path))?.text,contains('Concurrent paragraph'));
    expect(f.controller.tasks.single.statusId,'todo');
    await f.controller.setStatusId(f.controller.tasks.single,'in-progress');
    expect(f.controller.tasks.single.note.document.text,contains('Concurrent paragraph'));
  });

  test('task creation retries an exclusive filename without replacing another task',()async{
    final f=await _boundaryFixture();f.sync.raceCreate=true;
    final path=await f.controller.create(title:'New task');
    expect(path,'Tasks/New task-2.md');
    expect(f.controller.tasks.length,2);
    expect(f.controller.tasks.any((t)=>t.id=='other'),isTrue);
    expect(f.controller.tasks.any((t)=>t.title=='New task'),isTrue);
  });

  test('Kanban column update refuses a concurrent project body edit',()async{
    final f=await _boundaryFixture();
    const path='Projects/Test/_Project.md';
    await f.vault.saveLocal(path,'---\ntype: project\nproject: Test\n---\n# Test');
    final project=f.vault.index.byPath(path)!;
    f.sync.raceEdit=true;
    await expectLater(f.controller.setKanbanColumns(project,[(id:'todo',title:'To do')]),throwsA(isA<NoteRevisionChanged>()));
    expect((await f.vault.read(path))?.text,contains('Concurrent paragraph'));
    expect(f.vault.index.byPath(path)?.frontmatter['kanban_columns'],isNull);
  });

  test('task status change preserves a newer local body edit instead of saving stale snapshot', () async {
    final fixture=await _Fixture.create();
    addTearDown(fixture.dispose);
    await fixture.vault.saveLocal('Tasks/Stale.md',_task(id:'stale',title:'Task'));
    final stale=fixture.task('stale');
    await fixture.vault.saveLocal('Tasks/Stale.md',"${_task(id:'stale',title:'Task')}\nNewer body edit");
    await fixture.controller.setStatusId(stale,'in-progress');
    final latest=fixture.task('stale');
    expect(latest.note.document.text,contains('Newer body edit'));
    expect(latest.statusId,'in-progress');
  });

  test('task replaced under same path cannot be mutated through stale id', () async {
    final fixture=await _Fixture.create();
    addTearDown(fixture.dispose);
    await fixture.vault.saveLocal('Tasks/Reused.md',_task(id:'old',title:'Old'));
    final stale=fixture.task('old');
    await fixture.vault.saveLocal('Tasks/Reused.md',_task(id:'replacement',title:'Replacement'));
    await expectLater(fixture.controller.setDate(stale,DateTime(2026,12,24)),throwsStateError);
    expect(fixture.task('replacement').due,isNull);
    expect(fixture.controller.tasks.single.id,'replacement');
  });

  test('task snapshot from prior vault cannot mutate identical path and id in another vault', () async {
    final fixture=await _Fixture.create();
    addTearDown(fixture.dispose);
    await fixture.vault.saveLocal('Tasks/Same.md',_task(id:'same',title:'First'));
    final stale=fixture.task('same');
    await fixture.vault.initializeStoreForTesting(EncryptedObjectStore(rootDirectory:Directory('${fixture.root.path}/second')));
    await fixture.vault.saveLocal('Tasks/Same.md',_task(id:'same',title:'Second'));
    await expectLater(fixture.controller.setComplete(stale,true),throwsStateError);
    expect(fixture.task('same').title,'Second');
    expect(fixture.task('same').completed,isFalse);
  });

  test(
    'done status uses dependency checks and creates next occurrence',
    () async {
      final fixture = await _Fixture.create();
      addTearDown(fixture.dispose);
      await fixture.vault.saveLocal(
        'Tasks/Dependency.md',
        _task(id: 'dependency', title: 'Dependency'),
      );
      await fixture.vault.saveLocal(
        'Tasks/Recurring.md',
        _task(
          id: 'recurring',
          title: 'Recurring',
          recurrence: 'FREQ=DAILY',
          due: '2026-07-22',
          dependsOn: '[dependency]',
        ),
      );
      final recurring = fixture.task('recurring');

      await expectLater(
        fixture.controller.setStatusId(recurring, 'done'),
        throwsStateError,
      );
      await fixture.controller.setComplete(fixture.task('dependency'), true);
      await fixture.controller.setStatusId(recurring, 'done');

      expect(fixture.task('recurring').completed, isTrue);
      final next = fixture.controller.tasks.singleWhere(
        (task) => task.seriesId == 'recurring' && !task.completed,
      );
      expect(next.due, DateTime(2026, 7, 23));
    },
  );

  test(
    'next occurrence preserves scheduled-to-due and reminder offsets',
    () async {
      final fixture = await _Fixture.create();
      addTearDown(fixture.dispose);
      await fixture.vault.saveLocal(
        'Tasks/Window.md',
        _task(
          id: 'window',
          title: 'Window',
          recurrence: 'FREQ=MONTHLY',
          scheduled: '2026-01-31',
          due: '2026-02-02',
          remindAt: '2026-01-31T09:30:00',
        ),
      );

      await fixture.controller.setComplete(fixture.task('window'), true);

      final next = fixture.controller.tasks.singleWhere(
        (task) => task.seriesId == 'window' && !task.completed,
      );
      expect(next.scheduled, DateTime(2026, 2, 28));
      expect(next.due, DateTime(2026, 3, 2));
      expect(next.remindAt, DateTime(2026, 2, 28, 9, 30));
      expect(next.due!.difference(next.scheduled!), const Duration(days: 2));
    },
  );

  test('legacy task id is persisted before a project move', () async {
    final fixture = await _Fixture.create();
    addTearDown(fixture.dispose);
    await fixture.vault.saveLocal('Tasks/Legacy.md', '''---
type: task
status: todo
complete: false
---
# Legacy
''');
    final before = fixture.controller.tasks.single;

    await fixture.controller.assignProject(before, 'Vellum');

    final after = fixture.controller.tasks.single;
    expect(after.path, 'Projects/Vellum/Legacy.md');
    expect(after.id, before.id);
    expect(after.note.frontmatter['id'], before.id);
  });

  test('notification payload resolves and is consumed as a task', () async {
    final fixture = await _Fixture.create();
    addTearDown(fixture.dispose);
    await fixture.vault.saveLocal(
      'Tasks/Open.md',
      _task(id: 'open-me', title: 'Open me'),
    );
    await fixture.controller.initializeNotifications();

    fixture.notifications.open('open-me');

    expect(fixture.controller.takeOpenedTask()?.title, 'Open me');
    expect(fixture.controller.takeOpenedTask(), isNull);
  });

  test('timezone initialization sets the resolved IANA location', () async {
    await configureTaskTimezone(() async => 'Europe/Moscow');
    addTearDown(() => tz.setLocalLocation(tz.UTC));

    expect(tz.local.name, 'Europe/Moscow');
  });

  test('Linux notification delay is retained beyond 24 hours', () {
    final now = DateTime(2026, 7, 22, 12);
    final note = _Fixture.parse(
      _task(id: 'future', title: 'Future', remindAt: '2026-07-29T12:00:00'),
    );
    final task = TaskDefinition.fromNote(note);

    expect(taskNotificationDelay(task, now), const Duration(days: 7));
  });
}

class _Fixture {
  _Fixture(this.root, this.vault, this.notifications, this.controller);

  final Directory root;
  final VaultController vault;
  final _FakeNotifications notifications;
  final TaskController controller;

  static Future<_Fixture> create() async {
    final root = await Directory.systemTemp.createTemp('vellum-tasks-');
    final vault = VaultController();
    await vault.initializeStoreForTesting(
      EncryptedObjectStore(rootDirectory: root),
    );
    final notifications = _FakeNotifications();
    final controller = TaskController(
      vault,
      SyncController(vault),
      notifications,
    );
    return _Fixture(root, vault, notifications, controller);
  }

  TaskDefinition task(String id) =>
      controller.tasks.singleWhere((task) => task.id == id);

  Future<void> dispose() async {
    controller.dispose();
    if (await root.exists()) await root.delete(recursive: true);
  }

  static ParsedNote parse(String source) {
    return ObsidianParser().parse(
      VaultDocument(
        path: 'Tasks/Test.md',
        bytes: Uint8List.fromList(utf8.encode(source)),
        modifiedAt: DateTime(2026, 7, 22),
      ),
    );
  }
}

class _FakeNotifications implements TaskNotificationScheduler {
  void Function(String taskId)? onOpen;

  @override
  Future<void> initialize(void Function(String taskId) value) async {
    onOpen = value;
  }

  @override
  Future<void> reconcile(Iterable<TaskDefinition> tasks) async {}

  void open(String id) => onOpen?.call(id);

  @override
  void dispose() {}
}

String _task({
  required String id,
  required String title,
  String recurrence = '',
  String due = '',
  String scheduled = '',
  String remindAt = '',
  String dependsOn = '[]',
}) =>
    '''---
type: task
id: $id
status: todo
complete: false
due: $due
scheduled: $scheduled
remind_at: $remindAt
recurrence: $recurrence
series_id: ${recurrence.isEmpty ? '' : id}
depends_on: $dependsOn
---
# $title
''';
