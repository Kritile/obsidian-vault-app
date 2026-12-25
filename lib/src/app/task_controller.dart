import 'dart:io';
import 'dart:convert';

import 'package:cryptography/cryptography.dart';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../core/crypto/encrypted_object_store.dart';
import '../core/tasks/task_models.dart';
import '../core/tasks/task_notification_service.dart';
import '../core/vault/vault_models.dart';
import 'sync_controller.dart';
import 'vault_controller.dart';

class TaskDependencyBlocked extends StateError {
  TaskDependencyBlocked() : super('Сначала завершите зависимости задачи');
}

class TaskController extends ChangeNotifier {
  TaskController(this._vault, this._sync, this._notifications);

  final VaultController _vault;
  final SyncController _sync;
  final TaskNotificationScheduler _notifications;
  static const _captureChannel = MethodChannel('dev.pavelvault/quick_capture');
  String? pendingExternalSelection;
  bool notificationsEnabled = true;
  bool notificationsUpdating=false;
  String? notificationError;
  bool _notificationsInitialized=false,_disposed=false;
  Future<void> _notificationTail=Future.value();
  String? _pendingOpenedTaskId;
  final _taskOrigins = Expando<EncryptedObjectStore>('task-workspace');
  final _recurrenceWork = Expando<Map<String,Future<void>>>('task-recurrence');

  Future<String?> takeExternalSelection() async {
    if (!Platform.isAndroid) return null;
    try {
      pendingExternalSelection = await _captureChannel.invokeMethod<String>(
        'takeProcessText',
      );
    } on PlatformException {
      pendingExternalSelection = null;
    }
    final value = pendingExternalSelection;
    pendingExternalSelection = null;
    return value?.trim().isEmpty == true ? null : value?.trim();
  }

  List<TaskDefinition> get tasks => _vault.index.tasks.map((note) {
    final task = TaskDefinition.fromNote(note);
    if (_vault.ready) _taskOrigins[task] = _vault.store;
    return task;
  }).toList(growable: false);

  /// A card/dialog may outlive a refresh or profile switch. Read the actual
  /// latest note before changing fields, and never write an old task snapshot.
  Future<TaskDefinition> _currentTask(TaskDefinition task) async {
    if (!_vault.ready) throw StateError('Хранилище не открыто');
    final store = _vault.store;
    final origin = _taskOrigins[task];
    if (origin != null && !identical(origin, store)) {
      throw StateError('Задача относится к другому хранилищу');
    }
    final document = await _vault.read(task.path);
    if (!identical(_vault.store, store) || document == null) {
      throw StateError('Задача больше не доступна');
    }
    final note = _vault.parser.parse(document);
    if (note.type != VaultEntityType.task) throw StateError('Файл больше не является задачей');
    final latest = TaskDefinition.fromNote(note);
    if (latest.id != task.id) throw StateError('Задача под этим путём изменилась');
    _taskOrigins[latest] = store;
    return latest;
  }

  EncryptedObjectStore _taskStore(TaskDefinition latest) {
    final store = _taskOrigins[latest];
    if (store == null || !identical(_vault.store, store)) throw StateError('Хранилище изменилось');
    return store;
  }

  Future<String> _saveRevision(VaultDocument document,String source,EncryptedObjectStore store,{bool background=true}) async {
    final hash = document.contentHash ?? base64UrlEncode((await Sha256().hash(document.bytes)).bytes);
    if (!identical(_vault.store,store)) throw StateError('Хранилище изменилось');
    return background
        ? _sync.saveEditedNoteQueued(document.path, source, expectedHash:hash, expectedStore:store)
        : _sync.saveEditedNote(document.path, source, expectedHash:hash, expectedStore:store);
  }

  List<EmbeddedTask> get embedded => [
    for (final note in _vault.index.notes)
      if (note.type != VaultEntityType.task)
        for (final task in note.tasks) EmbeddedTask(note: note, task: task),
  ];

  Future<void> initializeNotifications()async{
    if(_disposed)return;
    try{
      await _notifications.initialize((taskId){
        if(_disposed)return;
        _pendingOpenedTaskId=taskId;notifyListeners();
      });
      _notificationsInitialized=true;
      if(!_disposed&&notificationError!=null){notificationError=null;notifyListeners();}
    }catch(_){
      if(!_disposed){notificationError='Не удалось инициализировать системные напоминания. Задачи остаются сохранены.';notifyListeners();}
      return;
    }
    await reconcileNotifications();
  }

  TaskDefinition? takeOpenedTask() {
    final id = _pendingOpenedTaskId;
    if (id == null) return null;
    _pendingOpenedTaskId = null;
    return tasks.where((task) => task.id == id).firstOrNull;
  }

  Future<void> reconcileNotifications(){
    final operation=_notificationTail.then((_)async{
      if(_disposed||notificationsEnabled&&!_vault.ready)return;
      notificationsUpdating=true;notifyListeners();
      try{
        await _notifications.reconcile(notificationsEnabled?tasks:const <TaskDefinition>[]);
        if(!_disposed)notificationError=null;
      }catch(_){
        if(!_disposed)notificationError='Не удалось обновить системные напоминания. Задачи остаются сохранены.';
      }finally{
        if(!_disposed){notificationsUpdating=false;notifyListeners();}
      }
    });
    _notificationTail=operation.then<void>((_){},onError:(Object _,StackTrace _){});
    return operation;
  }

  Future<void> retryNotifications()=>_notificationsInitialized?reconcileNotifications():initializeNotifications();

  Future<void> configureNotifications(bool enabled) async {
    if(_disposed)return;
    notificationsEnabled=enabled;
    notifyListeners();
    // Use the same serialized lane as task saves so a late schedule cannot
    // resurrect reminders after the user disables them.
    await reconcileNotifications();
  }

  List<TaskDefinition> select(TaskView view, {DateTime? now}) {
    final today = taskDay(now ?? DateTime.now());
    final weekStart = today.subtract(Duration(days: today.weekday - 1));
    final weekEnd = weekStart.add(const Duration(days: 7));
    final values = tasks.where((task) {
      final dates=[task.scheduled,task.due].whereType<DateTime>().map(taskDay);
      return switch(view){
        TaskView.inbox =>
          !task.completed &&
              task.project == null &&
              task.scheduled == null &&
              task.due == null,
        TaskView.today =>
          !task.completed && dates.any((date)=>date==today),
        TaskView.overdue =>
          !task.completed &&
              task.due != null &&
              taskDay(task.due!).isBefore(today),
        TaskView.week =>
          !task.completed&&dates.any((date)=>!date.isBefore(weekStart)&&date.isBefore(weekEnd)),
        TaskView.all => !task.completed,
        TaskView.completed => task.completed,
      };
    }).toList();
    values.sort(_compare);
    return values;
  }

  bool isBlocked(TaskDefinition task) {
    final byId = {for (final item in tasks) item.id: item};
    return task.dependencies.any((id) => byId[id]?.completed != true);
  }

  Future<String> create({
    required String title,
    String? project,
    String priority = 'medium',
    DateTime? due,
    DateTime? scheduled,
    DateTime? remindAt,
    String? recurrence,
    String? description,
    String? source,
    String? daily,
    List<String> dependencies = const [],
    String? seriesId,
    String? previousOccurrence,
  }) async {
    if (!_vault.ready) throw StateError('Хранилище не открыто');
    final store = _vault.store;
    final id = _newId();
    final folder = project == null || project.trim().isEmpty
        ? 'Tasks'
        : 'Projects/${_safeFileName(project)}';
    var path = await _uniquePath(folder, _safeFileName(title), store);
    final date = DateFormat('yyyy-MM-dd');
    final yamlList = dependencies.isEmpty
        ? '[]'
        : '[${dependencies.map(_yamlScalar).join(', ')}]';
    final text =
        '''---
type: task
id: $id
project: ${project == null ? '' : _yamlScalar(project)}
created: ${date.format(DateTime.now())}
status: todo
complete: false
priority: $priority
due: ${due == null ? '' : date.format(due)}
scheduled: ${scheduled == null ? '' : date.format(scheduled)}
remind_at: ${remindAt?.toIso8601String() ?? ''}
recurrence: ${recurrence == null ? '' : _yamlScalar(recurrence)}
series_id: ${seriesId ?? (recurrence == null ? '' : id)}
previous_occurrence: ${previousOccurrence ?? ''}
depends_on: $yamlList
daily: ${daily == null ? '' : _yamlScalar(daily)}
source: ${source == null ? '' : _yamlScalar(source)}
tags: [task]
---

# ${title.trim()}

## Описание

${description?.trim() ?? ''}

## Критерии готовности

- [ ]
''';
    var saved = false;
    for (var attempt=0;attempt<1000;attempt++) {
      if (!identical(_vault.store,store)) throw StateError('Хранилище изменилось');
      try {
        await _sync.saveNewNoteQueued(path,text,expectedStore:store);
        saved=true;
        break;
      } on NoteRevisionChanged {
        path=await _uniquePath(folder,_safeFileName(title),store);
      }
    }
    if (!saved) throw StateError('Не удалось подобрать свободное имя задачи');
    if (!identical(_vault.store, store)) return path;
    await reconcileNotifications();
    notifyListeners();
    return path;
  }

  // Keep factual task lifecycle transitions in the task's own revision.
  // A repeated click or a non-completion status change creates no new event.
  String _recordLifecycle(TaskDefinition task, String source, bool completed) {
    if (task.completed == completed) return source;
    final raw = task.note.frontmatter['vellum_task_history'];
    if (raw != null && raw is! List) {
      throw StateError('Некорректная история задачи; откройте её для проверки');
    }
    final history = raw is List ? List<Object?>.of(raw) : <Object?>[];
    final legacy = task.note.frontmatter['completed_at'] ??
        task.note.frontmatter['completion_date'] ?? task.note.frontmatter['completion'];
    if (legacy != null && legacy.toString().trim().isNotEmpty &&
        !history.any((row) => row is Map && row['event'] == 'completed' && row['at'].toString() == legacy.toString())) {
      history.add({'event':'completed','at':legacy.toString()});
    }
    final at = DateTime.now().toUtc().toIso8601String();
    history.add({'event':completed?'completed':'reopened','at':at});
    source = _vault.parser.updateFrontmatter(source,['vellum_task_history'],history);
    if (completed) source = _vault.parser.updateFrontmatter(source,['completed_at'],at);
    return source;
  }

  Future<void> setComplete(
    TaskDefinition task,
    bool complete, {
    bool force = false,
  }) async {
    task = await _currentTask(task);
    final store = _taskStore(task);
    if (complete && isBlocked(task) && !force) {
      throw TaskDependencyBlocked();
    }
    var source = _withPersistentId(task, task.note.document.text);
    source = _vault.parser.updateFrontmatter(source, ['complete'], complete);
    source = _vault.parser.updateFrontmatter(source, [
      'status',
    ], complete ? 'done' : 'todo');
    source = _recordLifecycle(task, source, complete);
    await _saveRevision(task.note.document,source,store);
    if (!identical(_vault.store, store)) {
      if (complete && task.recurrence != null) {
        throw StateError('Задача сохранена, но повторение не создано: хранилище изменилось');
      }
      return;
    }
    if (complete && task.recurrence != null) await _ensureNext(task,store);
    await reconcileNotifications();
    notifyListeners();
  }

  Future<void> setStatus(TaskDefinition task, TaskStatus status) async {
    final value = switch (status) {
      TaskStatus.todo => 'todo',
      TaskStatus.inProgress => 'in-progress',
      TaskStatus.blocked => 'blocked',
      TaskStatus.done => 'done',
    };
    await setStatusId(task, value);
  }

  Future<void> setStatusId(
    TaskDefinition task,
    String value, {
    bool force = false,
  }) async {
    if (value == 'done') {
      await setComplete(task, true, force: force);
      return;
    }
    task = await _currentTask(task);
    final store = _taskStore(task);
    var source = _withPersistentId(task, task.note.document.text);
    source = _vault.parser.updateFrontmatter(source, ['status'], value);
    source = _vault.parser.updateFrontmatter(source, [
      'complete',
    ], value == 'done');
    source = _recordLifecycle(task, source, false);
    await _saveRevision(task.note.document,source,store);
    if (!identical(_vault.store, store)) return;
    await reconcileNotifications();
    notifyListeners();
  }

  Future<void> setKanbanColumns(
    ParsedNote project,
    List<({String id, String title})> columns,
  ) async {
    if (!_vault.ready) throw StateError('Хранилище не открыто');
    if (columns.isEmpty || columns.any((item) => item.id.trim().isEmpty || item.title.trim().isEmpty) ||
        columns.map((item) => item.id).toSet().length != columns.length) {
      throw ArgumentError('Некорректные колонки Kanban');
    }
    final store = _vault.store;
    final document = await _vault.read(project.document.path);
    if (document == null || !identical(_vault.store, store)) throw StateError('Проект больше не доступен');
    final latest = _vault.parser.parse(document);
    if (latest.type != VaultEntityType.project ||
        (latest.frontmatter['project']?.toString() ?? latest.title) !=
        (project.frontmatter['project']?.toString() ?? project.title)) {
      throw StateError('Проект изменился');
    }
    final source = _vault.parser.updateFrontmatter(
      latest.document.text,
      ['kanban_columns'],
      columns
          .map((item) => <String, Object?>{'id': item.id, 'title': item.title})
          .toList(growable: false),
    );
    await _saveRevision(document,source,store);
    notifyListeners();
  }

  Future<void> assignProject(TaskDefinition task, String project) async {
    task = await _currentTask(task);
    final store = _taskStore(task);
    final source = _vault.parser.updateFrontmatter(
      _withPersistentId(task, task.note.document.text),
      ['project'],
      project,
    );
    // Preserve upload-before-move ordering for path changes.
    final revision=await _saveRevision(task.note.document,source,store,background:false);
    if (!identical(_vault.store, store)) {
      throw StateError('Задача сохранена, но перенос не выполнен: хранилище изменилось');
    }
    final target =
        'Projects/${_safeFileName(project)}/${task.path.split('/').last}';
    if (target != task.path) {
      await _sync.moveEditedNote(task.path,target,expectedHash:revision,expectedStore:store);
    }
    await reconcileNotifications();
    notifyListeners();
  }

  /// Update only priority in the latest revision, never overwrite a priority
  /// that was changed independently while the action menu was open.
  Future<void> setPriority(TaskDefinition original,String priority) async {
    if(!const {'high','medium','low'}.contains(priority)){
      throw ArgumentError.value(priority,'priority','Некорректный приоритет');
    }
    final task=await _currentTask(original);
    final store=_taskStore(task);
    if(task.priority==priority)return;
    if(task.priority!=original.priority){
      throw StateError('Приоритет задачи изменился. Откройте актуальную карточку.');
    }
    final source=_vault.parser.updateFrontmatter(
      _withPersistentId(task,task.note.document.text),['priority'],priority);
    await _saveRevision(task.note.document,source,store);
    if(identical(_vault.store,store))notifyListeners();
  }

  Future<void> setDate(TaskDefinition task,DateTime? value)=>
      setSchedule(task,due:value,scheduled:task.scheduled);

  Future<void> setSchedule(TaskDefinition original,{
    required DateTime? due,required DateTime? scheduled,
  })async{
    DateTime? day(DateTime? value)=>value==null?null:taskDay(value);
    due=day(due);scheduled=day(scheduled);
    final oldDue=day(original.due),oldScheduled=day(original.scheduled);
    final changeDue=due!=oldDue,changeScheduled=scheduled!=oldScheduled;
    final task=await _currentTask(original);
    final store=_taskStore(task);
    if(!changeDue&&!changeScheduled)return;
    if(changeDue&&day(task.due)!=oldDue||changeScheduled&&day(task.scheduled)!=oldScheduled){
      throw StateError('Даты задачи изменились на другом устройстве. Откройте актуальную карточку.');
    }
    var source=_withPersistentId(task,task.note.document.text);
    final format=DateFormat('yyyy-MM-dd');
    if(changeDue){source=_vault.parser.updateFrontmatter(source,['due'],due==null?null:format.format(due));}
    if(changeScheduled){source=_vault.parser.updateFrontmatter(source,['scheduled'],scheduled==null?null:format.format(scheduled));}
    await _saveRevision(task.note.document,source,store);
    if(!identical(_vault.store,store))return;
    await reconcileNotifications();
    notifyListeners();
  }

  Future<String> convertEmbedded(EmbeddedTask embedded) async => create(
    title: embedded.task.text,
    source:
        '[[${embedded.note.document.path.replaceFirst(RegExp(r'\.md$'), '')}]]',
  );

  Future<void> _ensureNext(TaskDefinition task,EncryptedObjectStore store) {
    final operations=_recurrenceWork[store]??={};
    final key=task.seriesId??task.id;
    final active=operations[key];
    if(active!=null)return active;
    final work=_createNext(task,store);
    operations[key]=work;
    return work.whenComplete((){
      if(identical(operations[key],work))operations.remove(key);
    });
  }

  Future<void> _createNext(TaskDefinition task,EncryptedObjectStore store) async {
    if(!identical(_vault.store,store))throw StateError('Хранилище изменилось');
    final recurrence = TaskRecurrence.parse(task.recurrence!);
    final basis = task.scheduled ?? task.due ?? DateTime.now();
    final next = recurrence.next(basis);
    final shift = next.difference(taskDay(basis));
    final nextScheduled = task.scheduled?.add(shift);
    final nextDue = task.due?.add(shift);
    final nextReminder = task.remindAt?.add(shift);
    final seriesId = task.seriesId ?? task.id;
    final alreadyExists = tasks.any(
      (item) =>
          item.seriesId == seriesId &&
          taskDay(item.scheduled ?? item.due ?? DateTime(0)) == next,
    );
    if (alreadyExists) return;
    await create(
      title: task.title,
      project: task.project,
      priority: task.priority,
      due: nextDue,
      scheduled: nextScheduled,
      remindAt: nextReminder,
      recurrence: task.recurrence,
      seriesId: seriesId,
      previousOccurrence: task.id,
      daily: task.daily,
      dependencies: task.dependencies,
    );
  }

  Future<String> _uniquePath(String folder,String name,EncryptedObjectStore store) async {
    for(var suffix=1;suffix<=1000;suffix++){
      if(!identical(_vault.store,store))throw StateError('Хранилище изменилось');
      final path=suffix==1?'$folder/$name.md':'$folder/$name-$suffix.md';
      final existing=await _vault.read(path);
      if(!identical(_vault.store,store))throw StateError('Хранилище изменилось');
      if(existing==null)return path;
    }
    throw StateError('Не удалось подобрать свободное имя задачи');
  }

  int _compare(TaskDefinition a, TaskDefinition b) {
    const priorities = {'high': 0, 'medium': 1, 'low': 2};
    final dateA = a.scheduled ?? a.due ?? DateTime(9999);
    final dateB = b.scheduled ?? b.due ?? DateTime(9999);
    final date = dateA.compareTo(dateB);
    if (date != 0) return date;
    return (priorities[a.priority] ?? 1).compareTo(priorities[b.priority] ?? 1);
  }

  String _newId() =>
      'task-${DateTime.now().toUtc().microsecondsSinceEpoch.toRadixString(36)}';

  String _withPersistentId(TaskDefinition task, String source) =>
      task.note.frontmatter['id'] == null
      ? _vault.parser.updateFrontmatter(source, ['id'], task.id)
      : source;

  String _safeFileName(String value) {
    final cleaned = value
        .trim()
        .replaceAll(RegExp(r'[/\\:*?"<>|]'), '-')
        .replaceAll(RegExp(r'\s+'), ' ')
        .replaceAll(RegExp(r'[. ]+$'), '');
    return cleaned.isEmpty ? 'Без названия' : cleaned;
  }

  String _yamlScalar(String value) =>
      '"${value.replaceAll('\\', '\\\\').replaceAll('"', '\\"')}"';

  @override
  void dispose() {
    _disposed=true;
    _notifications.dispose();
    super.dispose();
  }
}

extension _FirstOrNull<T> on Iterable<T> {
  T? get firstOrNull => isEmpty ? null : first;
}
