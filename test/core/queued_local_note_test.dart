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
  test('task completion updates local state and persists outbox before blocked upload returns',()async{
    final root=await Directory.systemTemp.createTemp('vellum-task-queued-');
    final vault=VaultController();
    await vault.initializeStoreForTesting(EncryptedObjectStore(rootDirectory:root));
    final remote=_GatedUpload();
    final engine=SyncEngine(local:vault.cache,store:vault.store,remote:remote);
    final sync=SyncController(vault,engineFactory:(_,_)=>engine);
    final tasks=TaskController(vault,sync,_NoNotifications());
    sync.configure(WebDavProfile(id:'profile-test',name:'Test',baseUrl:Uri.parse('https://example.invalid'),
      username:'test',password:'test'));
    addTearDown(()async{if(!remote.gate.isCompleted)remote.gate.complete();await sync.close();tasks.dispose();sync.dispose();vault.dispose();await root.delete(recursive:true);});
    const path='Tasks/Task.md';
    await vault.saveLocal(path,'---\ntype: task\nid: test-task\nstatus: todo\n---\n# Test');
    final saving=tasks.setComplete(tasks.tasks.single,true);
    await remote.started.future;
    final returned=await Future.any<bool>([
      saving.then((_)=>true),
      Future<bool>.delayed(const Duration(seconds:5),()=>false),
    ]);
    final stored=await vault.store.read('__sync_outbox_v1__');
    final queue=jsonDecode(utf8.decode(stored!)) as List;
    expect(tasks.tasks.single.completed,isTrue);
    expect(queue.any((item)=>item['path'].toString().startsWith('Resources/Лог жизни/Технические/')),isTrue);
    expect(queue.any((item)=>item['path']==path),isTrue);
    expect(remote.files,isEmpty);
    remote.gate.complete();
    await saving;
    await sync.close();
    expect(returned,isTrue,reason:'Task completion must not await network delivery');
    expect(utf8.decode(remote.files[path]!),contains('status: done'));
    expect(remote.files.keys.any((path)=>path.startsWith('Resources/Лог жизни/Технические/')),isTrue);
  });
  test('queued local record returns with durable outbox while remote upload is blocked',()async{
    final root=await Directory.systemTemp.createTemp('vellum-queued-local-');
    final vault=VaultController();
    await vault.initializeStoreForTesting(EncryptedObjectStore(rootDirectory:root));
    final remote=_GatedUpload();
    final engine=SyncEngine(local:vault.cache,store:vault.store,remote:remote);
    final sync=SyncController(vault,engineFactory:(_,_)=>engine);
    sync.configure(WebDavProfile(id:'profile-test',name:'Test',baseUrl:Uri.parse('https://example.invalid'),
      username:'test',password:'test'));
    addTearDown(()async{if(!remote.gate.isCompleted)remote.gate.complete();await sync.close();sync.dispose();vault.dispose();await root.delete(recursive:true);});
    const path='Notes/local.md';
    final saving=sync.saveNewNoteQueued(path,'local note',expectedStore:vault.store);
    await remote.started.future;
    final returned=await Future.any<bool>([
      saving.then((_)=>true),
      Future<bool>.delayed(const Duration(seconds:1),()=>false),
    ]);
    final stored=await vault.store.read('__sync_outbox_v1__');
    final queue=jsonDecode(utf8.decode(stored!)) as List;
    expect((await vault.read(path))?.text,'local note');
    expect(queue.any((item)=>item['path']==path),isTrue);
    expect(remote.files,isEmpty);
    remote.gate.complete();
    await saving;
    await sync.close();
    expect(returned,isTrue);
    expect(utf8.decode(remote.files[path]!),'local note');
  });
}
