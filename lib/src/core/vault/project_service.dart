import 'dart:convert';

import 'package:cryptography/cryptography.dart';
import 'package:intl/intl.dart';

import '../../app/sync_controller.dart';
import '../../app/vault_controller.dart';
import '../crypto/encrypted_object_store.dart';

import '../../shared/app_log.dart';
import 'project_note_definition.dart';
import 'vault_creation_support.dart';
import 'vault_models.dart';

final class ProjectService extends VaultCreationService {
  ProjectService(VaultController vault, this.sync) : super(vault, sync.saveNote);
  final SyncController sync;

  EncryptedObjectStore _store([EncryptedObjectStore? expected]) {
    if (!vault.ready || (expected != null && !identical(vault.store, expected))) {
      throw StateError('Хранилище было переключено');
    }
    return vault.store;
  }

  Future<String> _createUnique(String folder, String name, String source,
      EncryptedObjectStore store) async {
    for (var index = 1; index <= 1000; index++) {
      _store(store);
      final path = index == 1 ? '$folder/$name.md' : '$folder/$name-$index.md';
      if (await vault.read(path) != null) continue;
      _store(store);
      try {
        await sync.saveNewNoteIfAbsent(path, source, expectedStore: store);
        return path;
      } on NoteRevisionChanged {
        // Another writer won the filename. Never replace that file.
      }
    }
    throw StateError('Не удалось подобрать свободное имя материала');
  }

  Future<String> createProject({
    required String title,
    required String status,
    String description = '',
  }) async {
    final store = _store();
    final path = 'Projects/${safeFileName(title)}/_Project.md';
    if (await vault.read(path) != null) {
      throw StateError('Проект уже существует: $title');
    }
    final today = DateFormat('yyyy-MM-dd').format(DateTime.now());
    _store(store);
    await sync.saveNewNoteIfAbsent(path, '''---
type: project
project: ${yamlScalar(title)}
status: $status
archived: ${status == 'archived'}
created: $today
due:
tags: [project]
kanban_columns:
  - {id: todo, title: Запланировано}
  - {id: in-progress, title: В работе}
  - {id: blocked, title: Заблокировано}
  - {id: done, title: Готово}
---

# $title

```dataviewjs
await dv.view("Resources/Scripts/project-dashboard");
```

## Описание

$description

## Цели

- [ ]

## Ключевые ссылки

-
''', expectedStore: store);
    return path;
  }

  Future<String> createTask({
    required String project,
    required String title,
    required String priority,
    DateTime? due,
    String description = '',
  }) async {
    final store = _store();
    final folder = 'Projects/${safeFileName(project)}';
    final today = DateFormat('yyyy-MM-dd').format(DateTime.now());
    return _createUnique(folder, safeFileName(title), '''---
type: task
project: ${yamlScalar(project)}
created: $today
status: todo
complete: false
priority: $priority
hours: 0
due: ${due == null ? '' : DateFormat('yyyy-MM-dd').format(due)}
tags: [task]
---

# $title

```dataviewjs
await dv.view("Resources/Scripts/project-note-card");
```

## Описание

$description

## Критерии готовности

- [ ]
''', store);
  }

  Future<String> createNote({
    required String project,
    required String title,
    required String noteType,
    Map<String, String> sections = const {},
  }) async {
    final definition = projectNoteDefinition(noteType);
    final store = _store();
    final folder = 'Projects/${safeFileName(project)}';
    final today = DateFormat('yyyy-MM-dd').format(DateTime.now());
    final template = await vault.read(
      'Templates/Projects/${definition.templateName}.md',
    );
    _store(store);
    var source =
        template?.text ??
        '''---
type: project-note
note_type: ${definition.key}
project: {{project}}
created: {{created}}
tags: [${definition.key}]
aliases: []
---

# {{title}}

```dataviewjs
await dv.view("Resources/Scripts/project-note-card");
```

${definition.sections.map((section) => '## ${section.heading}\n\n').join('\n')}
''';
    source = source
        .replaceAll('{{project}}', yamlScalar(project))
        .replaceAll('{{created}}', today)
        .replaceAll('{{title}}', title.trim());
    for (final entry in sections.entries) {
      if (entry.value.trim().isNotEmpty) {
        source = vault.parser.replaceSection(
          source,
          entry.key,
          entry.value.trim(),
        );
      }
    }
    return _createUnique(folder, safeFileName(title), source, store);
  }

  Future<void> setArchived(ParsedNote project, bool archived, {EncryptedObjectStore? expectedStore}) async {
    final store = _store(expectedStore);
    final current = await vault.read(project.document.path);
    _store(store);
    if (current == null || current.metadataOnly || current.remoteOnly ||
        current.text != project.document.text || current.contentHash == null) {
      throw NoteRevisionChanged();
    }
    final hash = project.document.contentHash ?? base64UrlEncode((await Sha256().hash(project.document.bytes)).bytes);
    _store(store);
    var source = project.document.text;
    source = vault.parser.updateFrontmatter(source, [
      'status',
    ], archived ? 'archived' : 'active');
    source = vault.parser.updateFrontmatter(source, ['archived'], archived);
    await sync.saveEditedNote(project.document.path, source, expectedHash: hash, expectedStore: store);
    AppLog.info(
      'Project',
      '${archived ? 'Архивирован' : 'Восстановлен'} ${project.title}',
    );
  }

}
