// Diagnostic-only test file under tool/ intentionally uses real test storage APIs.
// ignore_for_file: invalid_use_of_visible_for_testing_member
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:pavel_vault/src/app/sync_controller.dart';
import 'package:pavel_vault/src/app/task_controller.dart';
import 'package:pavel_vault/src/core/tasks/task_models.dart';
import 'package:pavel_vault/src/core/tasks/task_notification_service.dart';
import 'package:pavel_vault/src/app/vault_controller.dart';
import 'package:pavel_vault/src/core/crypto/encrypted_object_store.dart';
import 'package:pavel_vault/src/core/sync/sync_engine.dart';
import 'package:pavel_vault/src/core/sync/webdav_client.dart';
import 'package:pavel_vault/src/core/sync/webdav_profile.dart';

class _GatedUpload extends WebDavClient{
  _GatedUpload():super(WebDavCredentials(baseUrl:Uri.parse('https://example.invalid'),username:'test',password:'test'));
  final started=Completer<void>(),gate=Completer<void>();
  final files=<String,Uint8List>{};
  @override
  Future<WebDavEntry?> entry(String path)async=>files.containsKey(path)?WebDavEntry(path:path,isDirectory:false,
    modifiedAt:DateTime.utc(2026,12,24),size:files[path]!.length,etag:'verified'):null;
  @override
  Future<Uint8List> download(String path)async=>files[path]!;
  @override
  Future<void> createDirectory(String path)async{}
  @override
  Future<String?> upload(String path,Uint8List bytes,{String? expectedEtag})async{
    if(!started.isCompleted)started.complete();await gate.future;files[path]=Uint8List.fromList(bytes);return 'verified';
  }
}
class _NoNotifications implements TaskNotificationScheduler {
  @override Future<void> initialize(void Function(String) onOpen) async {}
  @override Future<void> reconcile(Iterable<TaskDefinition> tasks) async {}
  @override void dispose() {}
}

void main(){
  test('two task completions and reopen persist before any slow WebDAV delivery',()async{
    final root=await Directory.systemTemp.createTemp('vellum-multi-queued-');
    final vault=VaultController();
    await vault.initializeStoreForTesting(EncryptedObjectStore(rootDirectory:root));
    final remote=_GatedUpload(),clock=Stopwatch()..start();
    final engine=SyncEngine(local:vault.cache,store:vault.store,remote:remote);
    final sync=SyncController(vault,engineFactory:(_,_)=>engine);
    final tasks=TaskController(vault,sync,_NoNotifications());
    sync.configure(WebDavProfile(id:'profile-test',name:'Test',baseUrl:Uri.parse('https://example.invalid'),
      username:'test',password:'test'));
    addTearDown(()async{if(!remote.gate.isCompleted)remote.gate.complete();await sync.close();tasks.dispose();sync.dispose();vault.dispose();await root.delete(recursive:true);});
    const a='Tasks/A.md',b='Tasks/B.md';
    await vault.saveLocal(a,'---\ntype: task\nid: a\nstatus: todo\n---\n# A');
    await vault.saveLocal(b,'---\ntype: task\nid: b\nstatus: todo\n---\n# B');
    TaskDefinition task(String id)=>tasks.tasks.singleWhere((value)=>value.id==id);
    final saving=tasks.setComplete(task('a'),true);
    await remote.started.future.timeout(const Duration(seconds:5));
    await saving.timeout(const Duration(seconds:5));
    await tasks.setComplete(task('b'),true).timeout(const Duration(seconds:5));
    await tasks.setComplete(task('a'),false).timeout(const Duration(seconds:5));
    expect(task('a').completed,isFalse);
    expect(task('b').completed,isTrue);
    final history=task('a').note.frontmatter['vellum_task_history'] as List;
    expect(history.map((event)=>(event as Map)['event']),['completed','reopened']);
    final queue=jsonDecode(utf8.decode((await vault.store.read('__sync_outbox_v1__'))!)) as List;
    expect(queue.any((item)=>item['path']==a),isTrue);
    expect(queue.any((item)=>item['path']==b),isTrue);
    expect(remote.files,isEmpty);
    // ignore: avoid_print
    print('SYNTHETIC CI | three local changes while all uploads blocked | ${clock.elapsedMilliseconds} ms');
    remote.gate.complete();
    await sync.close();
    expect(utf8.decode(remote.files[a]!),contains('status: todo'));
    expect(utf8.decode(remote.files[b]!),contains('status: done'));
    expect(remote.files.keys.any((path)=>path.startsWith('Resources/Лог жизни/Технические/')),isTrue);
  });
}
