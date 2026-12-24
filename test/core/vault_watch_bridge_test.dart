import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pavel_vault/src/app/sync_controller.dart';
import 'package:pavel_vault/src/app/task_controller.dart';
import 'package:pavel_vault/src/app/vault_controller.dart';
import 'package:pavel_vault/src/core/crypto/encrypted_object_store.dart';
import 'package:pavel_vault/src/core/tasks/task_models.dart';
import 'package:pavel_vault/src/core/vault/vault_models.dart';
import 'package:pavel_vault/src/core/tasks/task_notification_service.dart';
import 'package:pavel_vault/src/core/watch/vault_watch_bridge.dart';
import 'package:pavel_vault/src/core/watch/watch_protocol.dart';

class _Notifications implements TaskNotificationScheduler {
  @override
  Future<void> initialize(void Function(String taskId) onOpen) async {}
  @override
  Future<void> reconcile(Iterable<TaskDefinition> tasks) async {}
  @override
  void dispose() {}
}

class _RaceSync extends SyncController {
  _RaceSync(this.vault) : super(vault);
  final VaultController vault;
  bool race = true;
  Future<void> _manualEdit(String path) async {
    if (!race) return;
    race = false;
    final original = (await vault.read(path))!.text;
    final edited = vault.parser.updateFrontmatter(original,['step'],999);
    await vault.saveLocal(path,'$edited\nConcurrent manual paragraph');
  }
  @override
  Future<void> saveNote(String path,String source) async {
    await _manualEdit(path);
    await super.saveNote(path,source);
  }
  @override
  Future<String> saveEditedNote(String path,String source,{
    required String expectedHash,required EncryptedObjectStore expectedStore,
  }) async {
    await _manualEdit(path);
    return super.saveEditedNote(path,source,expectedHash:expectedHash,expectedStore:expectedStore);
  }
}

void main() {
  test('watch health import refuses a concurrent manual edit at save boundary', () async {
    final directory=await Directory.systemTemp.createTemp('vellum-watch-cas-');
    final vault=VaultController();
    await vault.initializeStoreForTesting(EncryptedObjectStore(rootDirectory:directory));
    final sync=_RaceSync(vault);
    final tasks=TaskController(vault,sync,_Notifications());
    final bridge=VaultWatchBridge(vault:vault,sync:sync,tasks:tasks,sessionAvailable:()=>true);
    addTearDown(() async { await sync.close();tasks.dispose();sync.dispose();vault.dispose();await directory.delete(recursive:true); });
    const path='Daily/23 December 2026.md';
    await vault.saveLocal(path,'---\ncreated: 2026-12-23\nstep:\nsleep:\ntags: [daily]\n---\n# Original');
    final health=WatchHealthSample.parse({
      'id':'race1','date':'2026-12-23','observedAt':'2026-12-23T18:00:00Z',
      'steps':6000,'sleepMinutes':450,
    });
    await expectLater(bridge.applyHealth('watch-test',health),throwsA(isA<NoteRevisionChanged>()));
    var daily=vault.parser.parse((await vault.read(path))!);
    expect(daily.frontmatter['step'],999);
    expect(daily.body,contains('Concurrent manual paragraph'));
    await bridge.applyHealth('watch-test',health);
    daily=vault.parser.parse((await vault.read(path))!);
    expect(daily.frontmatter['step'],999);
    expect(daily.frontmatter['sleep'],7.5);
    expect(daily.body,contains('Concurrent manual paragraph'));
  });

  test(
    'watch bridge uses the existing daily, preserves manual fields and deduplicates workout/event notes',
    () async {
      final directory = await Directory.systemTemp.createTemp('vellum-watch-');
      final vault = VaultController();
      await vault.initializeStoreForTesting(
        EncryptedObjectStore(rootDirectory: directory),
      );
      final sync = SyncController(vault);
      final tasks = TaskController(vault, sync, _Notifications());
      final bridge = VaultWatchBridge(
        vault: vault,
        sync: sync,
        tasks: tasks,
        sessionAvailable: () => true,
      );
      addTearDown(() async {
        await sync.close();
        tasks.dispose();
        sync.dispose();
        vault.dispose();
        await directory.delete(recursive: true);
      });
      const path = 'Daily/23 December 2026.md';
      await vault.saveLocal(path, '''---
created: 2026-12-23
step: 2500
sleep:
calories:
tags: [daily]
---
# Existing note

Preserve my manual diary text.
''');
      final health = WatchHealthSample.parse({
        'id': 'h1',
        'date': '2026-12-23',
        'observedAt': '2026-12-23T18:00:00Z',
        'steps': 6000,
        'sleepMinutes': 450,
        'calories': 200,
        'heartRate': 74,
        'workouts': [
          {'startTime': '2026-12-23T08:00:00Z', 'durationSeconds': 900},
        ],
      });
      await bridge.applyHealth('watch-test', health);
      var daily = vault.parser.parse((await vault.read(path))!);
      expect(daily.frontmatter['step'], 2500);
      expect(daily.frontmatter['sleep'], 7.5);
      expect(daily.frontmatter['calories'], 200);
      expect(daily.frontmatter['watch_heart_rate'], 74);
      expect(daily.body, contains('Preserve my manual diary text.'));
      await bridge.applyHealth('watch-test', health);
      expect(
        vault.index.notes
            .where((n) => n.frontmatter['type'] == 'watch-workout')
            .length,
        1,
      );
      expect(
        vault.index.notes
            .firstWhere((n) => n.frontmatter['type'] == 'watch-workout')
            .frontmatter
            .containsKey('sport'),
        false,
      );

      var source = daily.document.text;
      source = vault.parser.updateFrontmatter(source, ['calories'], 999);
      await vault.saveLocal(path, source);
      final newer = WatchHealthSample.parse({
        'id': 'h2',
        'date': '2026-12-23',
        'observedAt': '2026-12-23T19:00:00Z',
        'sleepMinutes': 435,
        'calories': 300,
      });
      await bridge.applyHealth('watch-test', newer);
      daily = vault.parser.parse((await vault.read(path))!);
      expect(daily.frontmatter['sleep'], 7.25);
      expect(daily.frontmatter['calories'], 999);

      // A watch import must also initialize the normal localized daily
      // template when there is no existing note for a day.
      await bridge.applyHealth(
        'watch-test',
        WatchHealthSample.parse({
          'id': 'h3',
          'date': '2026-12-24',
          'observedAt': '2026-12-24T10:00:00Z',
          'steps': 321,
        }),
      );
      final created = await vault.read('Daily/24 December 2026.md');
      expect(created, isNotNull);
      expect(vault.parser.parse(created!).frontmatter['step'], 321);

      final operation = WatchOperation.parse({
        'id': 'evt1',
        'kind': 'event.add',
        'at': '2026-12-23T19:00:00Z',
        'payload': {'title': 'Test quick log'},
      });
      await bridge.applyOperation('watch-test', operation);
      await bridge.applyOperation('watch-test', operation);
      expect(
        vault.index.notes
            .where((n) => n.frontmatter['type'] == 'life-event')
            .length,
        1,
      );
      final snapshot = await bridge.snapshot();
      expect(
        (snapshot['events'] as List).any(
          (e) => (e as Map)['title'] == 'Test quick log',
        ),
        true,
      );
    },
  );
}
