import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:pavel_vault/src/core/markdown/obsidian_parser.dart';
import 'package:pavel_vault/src/core/tasks/task_models.dart';
import 'package:pavel_vault/src/core/vault/vault_models.dart';

void main() {
  test('reads the open Markdown task schema', () {
    final task = TaskDefinition.fromNote(
      _note('Tasks/Test.md', '''---
type: task
id: task-42
status: in-progress
priority: high
project: Vellum
due: 2026-07-23
scheduled: 2026-07-22
remind_at: 2026-07-22T09:30:00+03:00
recurrence: FREQ=WEEKLY;BYDAY=WE
series_id: series-1
depends_on: [task-1, task-2]
---
# Проверить задачи
'''),
    );

    expect(task.id, 'task-42');
    expect(task.status, TaskStatus.inProgress);
    expect(task.project, 'Vellum');
    expect(task.due, DateTime(2026, 7, 23));
    expect(task.dependencies, ['task-1', 'task-2']);
    expect(task.completed, isFalse);
  });

  test('legacy task gets a stable path-derived id', () {
    final first = TaskDefinition.fromNote(
      _note('Tasks/Legacy.md', '''---
type: task
complete: false
---
# Legacy
'''),
    );
    final second = TaskDefinition.fromNote(
      _note('Tasks/Legacy.md', '''---
type: task
complete: false
---
# Changed title
'''),
    );
    expect(first.id, startsWith('legacy-'));
    expect(second.id, first.id);
  });

  test('recurrence calculates daily weekly and monthly occurrences', () {
    expect(
      TaskRecurrence.parse('FREQ=DAILY;INTERVAL=2').next(DateTime(2026, 7, 22)),
      DateTime(2026, 7, 24),
    );
    expect(
      TaskRecurrence.parse('FREQ=WEEKLY;BYDAY=FR').next(DateTime(2026, 7, 22)),
      DateTime(2026, 7, 24),
    );
    expect(
      TaskRecurrence.parse('FREQ=MONTHLY').next(DateTime(2026, 7, 22)),
      DateTime(2026, 8, 22),
    );
  });

  test('monthly recurrence clamps to the target month last day', () {
    expect(
      TaskRecurrence.parse('FREQ=MONTHLY').next(DateTime(2026, 1, 31)),
      DateTime(2026, 2, 28),
    );
    expect(
      TaskRecurrence.parse('FREQ=MONTHLY').next(DateTime(2028, 1, 31)),
      DateTime(2028, 2, 29),
    );
  });

  test('weekly BYDAY starts in the requested interval week', () {
    expect(
      TaskRecurrence.parse(
        'FREQ=WEEKLY;INTERVAL=2;BYDAY=FR',
      ).next(DateTime(2026, 7, 22)),
      DateTime(2026, 8, 7),
    );
  });

  test('weekly multi-day occurrence does not skip other days in the active week',(){
    final recurrence=TaskRecurrence.parse('FREQ=WEEKLY;INTERVAL=2;BYDAY=MO,WE,FR');
    expect(recurrence.next(DateTime(2026,7,20)),DateTime(2026,7,22));
    expect(recurrence.next(DateTime(2026,7,22)),DateTime(2026,7,24));
    expect(recurrence.next(DateTime(2026,7,24)),DateTime(2026,8,3));
  });
  test('invalid calendar dates do not silently become dates in the next month',(){
    expect(taskDate('2026-02-30'),isNull);
    expect(taskDate('2026-13-01'),isNull);
    expect(taskDate('2026-02-28'),DateTime(2026,2,28));
    expect(taskDate('2028-02-29T10:00:00Z'),DateTime(2028,2,29));
  });

  test('unsupported recurrence is rejected', () {
    expect(() => TaskRecurrence.parse('FREQ=YEARLY'), throwsFormatException);
  });
}

ParsedNote _note(String path, String source) => ObsidianParser().parse(
  VaultDocument(
    path: path,
    bytes: Uint8List.fromList(utf8.encode(source)),
    modifiedAt: DateTime(2026, 7, 22),
  ),
);
