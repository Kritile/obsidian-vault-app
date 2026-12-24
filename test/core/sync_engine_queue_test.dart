import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:dio/dio.dart';
import 'package:cryptography/cryptography.dart';
import 'package:pavel_vault/src/core/crypto/encrypted_object_store.dart';
import 'package:pavel_vault/src/core/sync/sync_engine.dart';
import 'package:pavel_vault/src/core/sync/sync_models.dart';
import 'package:pavel_vault/src/core/sync/storage_capacity_service.dart';
import 'package:pavel_vault/src/core/sync/webdav_client.dart';
import 'package:pavel_vault/src/core/vault/vault_models.dart';
import 'package:pavel_vault/src/core/vault/vault_repository.dart';

void main() {
  test('failed quarantine write leaves original outbox untouched and prevents network writes',()async{
    final local=_MemoryVault()..put('new.md','local');
    final store=_FailingQuarantineStore();
    final corrupt=Uint8List.fromList(utf8.encode('broken'));
    await store.write('__sync_outbox_v1__',corrupt);
    final remote=_FakeWebDav();
    final engine=SyncEngine(local:local,store:store,remote:remote);
    addTearDown(engine.close);
    await expectLater(engine.synchronizeFile('new.md'),throwsStateError);
    expect(await store.read('__sync_outbox_v1__'),orderedEquals(corrupt));
    expect(remote.uploads,isEmpty);
  });

  test('corrupt persisted queue is quarantined verbatim and never uploaded',()async{
    final local=_MemoryVault()..put('new.md','new content');
    final store=_MemoryStore();
    final corrupt=Uint8List.fromList(utf8.encode('not valid queue JSON'));
    await store.write('__sync_outbox_v1__',corrupt);
    final remote=_FakeWebDav();
    final engine=SyncEngine(local:local,store:store,remote:remote);
    addTearDown(engine.close);
    await engine.synchronizeFile('new.md');
    final backup=store._values.entries.singleWhere((entry)=>entry.key.startsWith('__sync_outbox_quarantine_v1__:'));
    expect(backup.value,orderedEquals(corrupt));
    expect(engine.outboxQuarantineCount,1);
    expect(isInternalVaultStoreKey(backup.key),isTrue);
    expect(isLocalVaultPreferenceKey(backup.key),isTrue);
    expect(remote.values.keys,['new.md']);
    expect(engine.queue,isEmpty);
  });

  test('invalid rows retain exact encrypted queue snapshot while valid rows survive',()async{
    final local=_MemoryVault()..put('valid.md','existing');
    final store=_MemoryStore();
    final raw=Uint8List.fromList(utf8.encode(jsonEncode([
      {'broken':'row'},
      SyncQueueEntry(path:'valid.md',state:SyncQueueState.error,updatedAt:DateTime.utc(2026),retryable:false,error:'review').toJson(),
    ])));
    await store.write('__sync_outbox_v1__',raw);
    final remote=_FakeWebDav();
    final engine=SyncEngine(local:local,store:store,remote:remote);
    addTearDown(engine.close);
    await engine.restorePending();
    final backup=store._values.entries.singleWhere((entry)=>entry.key.startsWith('__sync_outbox_quarantine_v1__:'));
    expect(backup.value,orderedEquals(raw));
    expect(engine.queue.single.path,'valid.md');
    expect(remote.uploads,isEmpty);
  });

  test('new nested upload never overwrites a file created remotely during MKCOL',()async{
    const path='Folder/new.md';
    final local=_MemoryVault()..put(path,'local draft');
    final remote=_DirectoryRaceWebDav()..racePath=path;
    final engine=SyncEngine(local:local,store:_MemoryStore(),remote:remote);
    addTearDown(engine.close);
    final result=await engine.synchronizeFile(path);
    expect(result.conflicts.single.path,path);
    expect(utf8.decode(remote.values[path]!),'other device');
    expect(remote.uploads,isEmpty);
    expect((await local.read(path))!.text,'local draft');
  });

  test('nested move does not overwrite destination created during MKCOL',()async{
    final local=_MemoryVault()..put('old.md','original');
    final remote=_DirectoryRaceWebDav()..put('old.md','original');
    final engine=SyncEngine(local:local,store:_MemoryStore(),remote:remote);
    addTearDown(engine.close);
    await engine.synchronize();
    await local.move('old.md','Folder/new.md');
    remote.racePath='Folder/new.md';
    await expectLater(engine.synchronizeMove('old.md','Folder/new.md'),throwsA(isA<WebDavPreconditionFailed>()));
    expect(utf8.decode(remote.values['old.md']!),'original');
    expect(utf8.decode(remote.values['Folder/new.md']!),'other device');
    expect((await local.read('Folder/new.md'))!.text,'original');
  });

  test('nested move does not remove source changed remotely during MKCOL',()async{
    final local=_MemoryVault()..put('old.md','original');
    final remote=_DirectoryRaceWebDav()..put('old.md','original');
    final engine=SyncEngine(local:local,store:_MemoryStore(),remote:remote);
    addTearDown(engine.close);
    await engine.synchronize();
    await local.move('old.md','Folder/new.md');
    remote.racePath='old.md';
    await expectLater(engine.synchronizeMove('old.md','Folder/new.md'),throwsA(isA<WebDavPreconditionFailed>()));
    expect(utf8.decode(remote.values['old.md']!),'other device');
    expect(remote.values.containsKey('Folder/new.md'),isFalse);
    expect((await local.read('Folder/new.md'))!.text,'original');
  });

  test('existing nested file update does not recreate its known parent directories',()async{
    const path='Folder/old.md';
    final local=_MemoryVault()..put(path,'original');
    final remote=_DirectoryRaceWebDav()..put(path,'original');
    final engine=SyncEngine(local:local,store:_MemoryStore(),remote:remote);
    addTearDown(engine.close);
    await engine.synchronize();
    local.put(path,'edited');
    final result=await engine.synchronizeFile(path);
    expect(result.uploaded,1);
    expect(remote.directoryCalls,0);
    expect(utf8.decode(remote.values[path]!),'edited');
  });


  test('automatic retry delay is capped and never schedules a nonretryable conflict',(){
    final now=DateTime.utc(2026,12,24);
    SyncQueueEntry row(int attempts,{bool retryable=true})=>SyncQueueEntry(path:'note.md',state:SyncQueueState.error,
      updatedAt:now,attempts:attempts,retryable:retryable);
    expect(row(1).nextAutomaticRetryAt,now.add(const Duration(seconds:30)));
    expect(row(2).nextAutomaticRetryAt,now.add(const Duration(minutes:1)));
    expect(row(999).nextAutomaticRetryAt,now.add(const Duration(minutes:15)));
    expect(row(999,retryable:false).nextAutomaticRetryAt,isNull);
    expect(row(1).automaticRetryDue(now.add(const Duration(seconds:29))),isFalse);
    expect(row(1).automaticRetryDue(now.add(const Duration(seconds:30))),isTrue);
  });

  test('automatic retry respects persisted backoff while manual retry bypasses it',()async{
    final local=_MemoryVault()..put('note.md','draft');
    final store=_MemoryStore(),failing=_FailingWebDav();
    final engine=SyncEngine(local:local,store:store,remote:failing);
    await expectLater(engine.synchronizeFile('note.md'),throwsA(isA<DioException>()));
    final failure=engine.queue.single;
    expect(failure.attempts,1);
    await engine.retryPending(automatic:true,now:failure.updatedAt);
    expect(engine.queue.single.state,SyncQueueState.error);
    expect(engine.queue.single.attempts,1);
    await engine.retryPending(automatic:true,now:failure.updatedAt.add(const Duration(seconds:31)));
    await engine.close();
    expect(engine.queue.single.attempts,2);
    final secondFailure=engine.queue.single;
    final recovered=_FakeWebDav();
    final second=SyncEngine(local:local,store:store,remote:recovered);
    await second.retryPending(automatic:true,now:secondFailure.updatedAt.add(const Duration(seconds:31)));
    expect(second.queue.single.attempts,2);
    // The user explicitly retries when internet is back.
    await second.retryPending(automatic:false,now:secondFailure.updatedAt);
    await second.close();
    expect(second.queue,isEmpty);
    expect(utf8.decode(recovered.values['note.md']!),'draft');
  });


  test('queued upload followed by explicit delete persists the delete, not a stale upload', () async {
    final local = _MemoryVault()..put('note.md','original');
    final remote = _FakeWebDav()..put('note.md','original');
    final engine=SyncEngine(local:local,store:_MemoryStore(),remote:remote);
    await engine.synchronize();
    remote.listStarted=Completer<void>();
    remote.listGate=Completer<void>();
    final full=engine.synchronize();
    await remote.listStarted.future;
    final upload=engine.synchronizeFile('note.md');
    await local.delete('note.md');
    final deletion=engine.synchronizeDelete('note.md');
    // Keep the worker moving even when the identity assertion would fail.
    final distinct=!identical(upload,deletion);
    final kind=engine.queue.single.kind;
    final consumedUpload=upload.then<void>((_) {},onError:(Object _,StackTrace _){});
    final consumedDelete=deletion.then<void>((_) {},onError:(Object _,StackTrace _){});
    remote.listGate!.complete();
    await full;await consumedUpload;await consumedDelete;
    expect(distinct,isTrue);
    expect(kind,SyncOperationKind.delete);
    expect(remote.values.containsKey('note.md'),isFalse);
    expect(engine.queue,isEmpty);
    await engine.close();
  });

  test('queued upload followed by explicit rename retains the move intent', () async {
    final local = _MemoryVault()..put('old.md','original');
    final remote = _FakeWebDav()..put('old.md','original');
    final engine=SyncEngine(local:local,store:_MemoryStore(),remote:remote);
    await engine.synchronize();
    remote.listStarted=Completer<void>();
    remote.listGate=Completer<void>();
    final full=engine.synchronize();
    await remote.listStarted.future;
    final upload=engine.synchronizeFile('old.md');
    await local.move('old.md','new.md');
    final moving=engine.synchronizeMove('old.md','new.md');
    final distinct=!identical(upload,moving);
    final kind=engine.queue.single.kind;
    final consumedUpload=upload.then<void>((_) {},onError:(Object _,StackTrace _){});
    final consumedMove=moving.then<void>((_) {},onError:(Object _,StackTrace _){});
    remote.listGate!.complete();
    await full;await consumedUpload;await consumedMove;
    expect(distinct,isTrue);
    expect(kind,SyncOperationKind.move);
    expect(remote.values.containsKey('old.md'),isFalse);
    expect(utf8.decode(remote.values['new.md']!),'original');
    expect(engine.queue,isEmpty);
    await engine.close();
  });

  test('recreated note supersedes a queued deletion before network work begins', () async {
    final local = _MemoryVault()..put('note.md','original');
    final remote = _FakeWebDav()..put('note.md','original');
    final engine=SyncEngine(local:local,store:_MemoryStore(),remote:remote);
    await engine.synchronize();
    remote.listStarted=Completer<void>();
    remote.listGate=Completer<void>();
    final full=engine.synchronize();
    await remote.listStarted.future;
    await local.delete('note.md');
    final deletion=engine.synchronizeDelete('note.md');
    local.put('note.md','recreated');
    final upload=engine.synchronizeFile('note.md');
    final distinct=!identical(upload,deletion);
    final consumedUpload=upload.then<void>((_) {},onError:(Object _,StackTrace _){});
    final consumedDelete=deletion.then<void>((_) {},onError:(Object _,StackTrace _){});
    remote.listGate!.complete();
    await full;await consumedUpload;await consumedDelete;
    expect(distinct,isTrue);
    expect(utf8.decode(remote.values['note.md']!),'recreated');
    expect(engine.queue,isEmpty);
    await engine.close();
  });

  test('a new save during initial outbox read preserves other persisted pending operations', () async {
    final local=_MemoryVault()..put('new.md','new content');
    final store=_DelayedInitialOutboxStore();
    await store.write('__sync_outbox_v1__',Uint8List.fromList(utf8.encode(jsonEncode([
      SyncQueueEntry(path:'old.md',state:SyncQueueState.error,updatedAt:DateTime.utc(2026),
        retryable:false,error:'awaiting review').toJson(),
    ]))));
    final remote=_FakeWebDav();
    final engine=SyncEngine(local:local,store:store,remote:remote);
    final restoration=engine.restorePending();
    await store.started.future;
    final saving=engine.synchronizeFile('new.md');
    await Future<void>.delayed(Duration.zero);
    store.gate.complete();
    await restoration;
    await saving;
    expect(engine.queue.single.path,'old.md');
    expect(engine.queue.single.error,'awaiting review');
    final persisted=jsonDecode(utf8.decode((await store.read('__sync_outbox_v1__'))!)) as List;
    expect(persisted.single['path'],'old.md');
    expect(utf8.decode(remote.values['new.md']!),'new content');
    await engine.close();
  });

  test('corrupt persisted outbox cannot remove a new in-memory save', () async {
    final local=_MemoryVault()..put('new.md','new content');
    final store=_MemoryStore();
    await store.write('__sync_outbox_v1__',Uint8List.fromList(utf8.encode('not valid JSON')));
    final remote=_FakeWebDav();
    final engine=SyncEngine(local:local,store:store,remote:remote);
    await engine.synchronizeFile('new.md');
    expect(utf8.decode(remote.values['new.md']!),'new content');
    expect(engine.queue,isEmpty);
    await engine.close();
  });

  test('empty remote file deleted after comparison is not the same revision', () async {
    final local=_MemoryVault();
    final remote=_FakeWebDav()..put('note.md','base');
    final engine=SyncEngine(local:local,store:_MemoryStore(),remote:remote);
    await engine.synchronize();
    local.put('note.md','local edit');
    remote.put('note.md','');
    final conflict=(await engine.synchronize()).conflicts.single;
    await remote.delete('note.md');
    await expectLater(engine.resolve(conflict,ConflictResolution.remote),throwsA(isA<WebDavPreconditionFailed>()));
    expect((await local.read('note.md'))?.text,'local edit');
    await engine.close();
  });

  test('missing remote recreated as empty during review is not the same revision', () async {
    final local=_MemoryVault();
    final remote=_FakeWebDav()..put('note.md','base');
    final engine=SyncEngine(local:local,store:_MemoryStore(),remote:remote);
    await engine.synchronize();
    local.put('note.md','local edit');
    await remote.delete('note.md');
    final conflict=(await engine.synchronize()).conflicts.single;
    remote.put('note.md','');
    await expectLater(engine.resolve(conflict,ConflictResolution.local),throwsA(isA<WebDavPreconditionFailed>()));
    expect(remote.values['note.md'],isEmpty);
    expect((await local.read('note.md'))?.text,'local edit');
    await engine.close();
  });
  
  test('empty local file deleted after comparison is not an explicit confirmed deletion', () async {
    final local=_MemoryVault();
    final remote=_FakeWebDav()..put('note.md','base');
    final engine=SyncEngine(local:local,store:_MemoryStore(),remote:remote);
    await engine.synchronize();
    local.put('note.md','');
    remote.put('note.md','remote edit');
    final conflict=(await engine.synchronize()).conflicts.single;
    await local.delete('note.md');
    await expectLater(engine.resolve(conflict,ConflictResolution.local),throwsA(isA<StateError>()));
    expect(utf8.decode(remote.values['note.md']!),'remote edit');
    await engine.close();
  });

  test('full download does not overwrite edit arriving immediately before local write', () async {
    final local = _DownloadRaceVault();
    final remote = _FakeWebDav()..put('note.md','base');
    final engine = SyncEngine(local: local, store: _MemoryStore(), remote: remote);
    await engine.synchronize();
    remote.put('note.md','remote revision');
    local.raceNextWrite = true;
    final result = await engine.synchronize();
    expect((await local.read('note.md'))?.text,'new local edit');
    expect(result.downloaded,0);
    expect(result.conflicts.single.local,utf8.encode('new local edit'));
    expect(result.conflicts.single.remote,utf8.encode('remote revision'));
    expect(result.conflicts.single.base,utf8.encode('base'));
    await engine.close();
  });

  test(
    'file sync waits for full sync and queued saves coalesce by path',
    () async {
      final local = _MemoryVault()..put('note.md', 'version 1');
      final remote = _FakeWebDav()..listGate = Completer<void>();
      final engine = SyncEngine(
        local: local,
        store: _MemoryStore(),
        remote: remote,
      );

      final full = engine.synchronize();
      await remote.listStarted.future;

      local.put('note.md', 'version 2');
      final firstSave = engine.synchronizeFile('note.md');
      local.put('note.md', 'version 3');
      final secondSave = engine.synchronizeFile('note.md');

      expect(identical(firstSave, secondSave), isTrue);
      remote.listGate!.complete();
      await full;
      await firstSave;

      expect(remote.uploads.map(utf8.decode), ['version 1', 'version 3']);
    },
  );

  test(
    'save during active file upload schedules one fresh follow-up',
    () async {
      final local = _MemoryVault()..put('note.md', 'version 1');
      final remote = _FakeWebDav()..firstUploadGate = Completer<void>();
      final engine = SyncEngine(
        local: local,
        store: _MemoryStore(),
        remote: remote,
      );

      final activeSave = engine.synchronizeFile('note.md');
      await remote.uploadStarted.future;

      local.put('note.md', 'version 2');
      final followUp = engine.synchronizeFile('note.md');
      local.put('note.md', 'version 3');
      final coalesced = engine.synchronizeFile('note.md');

      expect(identical(followUp, coalesced), isTrue);
      remote.firstUploadGate!.complete();
      await activeSave;
      await followUp;

      expect(remote.uploads.map(utf8.decode), ['version 1', 'version 3']);
    },
  );

  test('close rejects new work and waits for the active queue', () async {
    final local = _MemoryVault()..put('note.md', 'version 1');
    final remote = _FakeWebDav()..firstUploadGate = Completer<void>();
    final engine = SyncEngine(
      local: local,
      store: _MemoryStore(),
      remote: remote,
    );

    final active = engine.synchronizeFile('note.md');
    await remote.uploadStarted.future;
    var closed = false;
    final closing = engine.close().then((_) => closed = true);

    await Future<void>.delayed(Duration.zero);
    expect(closed, isFalse);
    await expectLater(engine.synchronize(), throwsA(isA<StateError>()));

    remote.firstUploadGate!.complete();
    await active;
    await closing;
    expect(closed, isTrue);
    expect(remote.closeCalls, 1);
    await engine.close();
    expect(remote.closeCalls, 1);
  });

  test('borrowed WebDAV client remains open after engine close', () async {
    final remote = _FakeWebDav();
    final engine = SyncEngine(local: _MemoryVault(), store: _MemoryStore(),
      remote: remote, ownsRemote: false);
    await engine.close();
    await engine.close();
    expect(remote.closeCalls, 0);
    remote.close();
  });

  test('delayed outbox restore does not start network after close', () async {
    final local = _MemoryVault()..put('note.md', 'offline');
    final store = _GatedOutboxStore();
    await store.write('__sync_outbox_v1__', Uint8List.fromList(utf8.encode(jsonEncode([
      SyncQueueEntry(path: 'note.md', state: SyncQueueState.waiting,
        updatedAt: DateTime.utc(2026)).toJson(),
    ]))));
    final remote = _FakeWebDav();
    final engine = SyncEngine(local: local, store: store, remote: remote);
    final restore = engine.restorePending();
    await store.started.future;
    await engine.close();
    store.gate.complete();
    await restore;
    await Future<void>.delayed(Duration.zero);
    expect(remote.uploads, isEmpty);
    expect(remote.closeCalls, 1);
    expect(engine.queue.single.state, SyncQueueState.waiting);
  });

  test('failed upload remains in encrypted outbox and is restored', () async {
    final local = _MemoryVault()..put('note.md', 'offline change');
    final store = _MemoryStore();
    final failing = _FailingWebDav();
    final snapshots = <List<SyncQueueEntry>>[];
    final first = SyncEngine(
      local: local,
      store: store,
      remote: failing,
      onQueueChanged: (entries) => snapshots.add(entries),
    );

    await expectLater(
      first.synchronizeFile('note.md'),
      throwsA(isA<DioException>()),
    );
    expect(snapshots.last.single.state, SyncQueueState.error);
    expect(store._values['__sync_outbox_v1__'], isNotNull);
    await first.close();

    final recovered = _FakeWebDav();
    final second = SyncEngine(local: local, store: store, remote: recovered);
    await second.restorePending();
    await recovered.uploadStarted.future;
    await Future<void>.delayed(const Duration(milliseconds: 10));
    expect(second.queue, isEmpty);
    await second.close();
  });

  test(
    'full sync stops before writes when local space is insufficient',
    () async {
      final remote = _FakeWebDav()
        ..entries = [
          WebDavEntry(
            path: 'large.bin',
            isDirectory: false,
            modifiedAt: DateTime(2026),
            size: 1024,
          ),
        ];
      final engine = SyncEngine(
        local: _MemoryVault(),
        store: _MemoryStore(),
        remote: remote,
        capacity: _NoSpace(),
      );

      await expectLater(
        engine.synchronize(),
        throwsA(isA<InsufficientSpaceException>()),
      );
      expect(remote.downloads, isEmpty);
    },
  );

  test('WebDAV quota is checked when local space is unknown', () async {
    final local = _MemoryVault()..put('note.md', 'upload');
    final remote = _FakeWebDav();
    final engine = SyncEngine(
      local: local,
      store: _MemoryStore(),
      remote: remote,
      capacity: _UnknownSpace(),
    );

    await engine.synchronize();

    expect(remote.quotaCalls, 1);
  });

  test('failed local deletion remains as delete operation in outbox', () async {
    final local = _MemoryVault();
    final remote = _FailingDeleteWebDav()..put('deleted.md', 'a');
    final engine = SyncEngine(local: local, store: _MemoryStore(), remote: remote);
    await engine.synchronize();
    await local.delete('deleted.md');

    await expectLater(
      engine.synchronizeDelete('deleted.md'),
      throwsA(isA<DioException>()),
    );

    expect(engine.queue.single.kind, SyncOperationKind.delete);
    expect(engine.queue.single.state, SyncQueueState.error);
    expect(engine.queue.single.retryable, isTrue);
  });

  test('unchanged metadata sync performs no payload reads or GET', () async {
    final local = _MetadataVault();
    final remote = _FakeWebDav()..put('existing.bin', 'body');
    final engine = SyncEngine(local: local, store: _MemoryStore(), remote: remote);
    await engine.synchronize();
    local.reads = 0;
    remote.downloads.clear();
    final result = await engine.synchronize();
    expect(result.downloaded, 0);
    expect(local.reads, 0);
    expect(local.lists, 0);
    expect(remote.downloads, isEmpty);
  });

  test('no ETag uses modification time and size, detects changed bytes', () async {
    final local = _MetadataVault();
    final remote = _FakeWebDav()..withoutEtags = true;
    remote.put('note.md', 'first');
    final engine = SyncEngine(local: local, store: _MemoryStore(), remote: remote);
    await engine.synchronize();
    remote.downloads.clear();
    await engine.synchronize();
    expect(remote.downloads, isEmpty);
    remote.put('note.md', 'other');
    expect((await engine.synchronize()).downloaded, 1);
    expect((await local.read('note.md'))?.text, 'other');
  });

  test('missing local object is restored, not deleted from WebDAV', () async {
    final local = _MetadataVault();
    final remote = _FakeWebDav()..put('note.md', 'original');
    final engine = SyncEngine(local: local, store: _MemoryStore(), remote: remote);
    await engine.synchronize();
    await local.delete('note.md');
    expect((await engine.synchronize()).downloaded, 1);
    expect((await local.read('note.md'))?.text, 'original');
    expect(remote.values.containsKey('note.md'), isTrue);
  });

  test('remote deletion retains local bytes until explicit resolution', () async {
    final local = _MetadataVault();
    final remote = _FakeWebDav()..put('note.md', 'original');
    final engine = SyncEngine(local: local, store: _MemoryStore(), remote: remote);
    await engine.synchronize();
    remote.values.remove('note.md');
    final result = await engine.synchronize();
    expect(result.conflicts.single.path, 'note.md');
    expect((await local.read('note.md'))?.text, 'original');
    expect(remote.uploads, isEmpty);
  });

  test('point upload checks content even if server ignores conditions', () async {
    final local = _MetadataVault();
    final remote = _FakeWebDav()..put('note.md', 'base');
    final engine = SyncEngine(local: local, store: _MemoryStore(), remote: remote);
    await engine.synchronize();
    local.put('note.md', 'local');
    remote.put('note.md', 'other');
    final result = await engine.synchronizeFile('note.md');
    expect(result.conflicts.single.path, 'note.md');
    expect(utf8.decode(remote.values['note.md']!), 'other');
    expect(remote.uploads, isEmpty);
  });

  test('interrupted upload recognized by exact remote content on recovery', () async {
    final local = _MemoryVault()..put('note.md', 'local');
    final store = _MemoryStore();
    final remote = _FakeWebDav()..failAfterUpload = true;
    final engine = SyncEngine(local: local, store: store, remote: remote, ownsRemote: false);
    await expectLater(engine.synchronizeFile('note.md'), throwsA(isA<DioException>()));
    await engine.close();
    final reopened = SyncEngine(local: local, store: store, remote: remote);
    await reopened.restorePending();
    await reopened.close();
    expect(remote.uploads, hasLength(1));
    expect(reopened.queue, isEmpty);
  });

  test('explicit deletion refuses changed remote and preserves it', () async {
    final local = _MemoryVault();
    final remote = _FakeWebDav()..put('note.md', 'base');
    final engine = SyncEngine(local: local, store: _MemoryStore(), remote: remote);
    await engine.synchronize();
    await local.delete('note.md');
    remote.put('note.md', 'other');
    await expectLater(engine.synchronizeDelete('note.md'), throwsA(isA<WebDavPreconditionFailed>()));
    expect(utf8.decode(remote.values['note.md']!), 'other');
  });

  test('conflict resolution preserves a newer local edit during remote upload', () async {
    final local = _MemoryVault();
    final remote = _FakeWebDav()..put('note.md', 'base');
    final engine = SyncEngine(local: local, store: _MemoryStore(), remote: remote);
    await engine.synchronize();
    local.put('note.md', 'local');
    remote.put('note.md', 'remote');
    final conflict = (await engine.synchronizeFile('note.md')).conflicts.single;
    remote.firstUploadGate = Completer<void>();
    final resolution = engine.resolve(conflict, ConflictResolution.merged,
      merged: Uint8List.fromList(utf8.encode('merged')));
    final expected = expectLater(resolution, throwsA(isA<StateError>()));
    await remote.uploadStarted.future;
    local.put('note.md', 'newer edit');
    remote.firstUploadGate!.complete();
    await expected;
    expect((await local.read('note.md'))?.text, 'newer edit');
    expect(utf8.decode(remote.values['note.md']!), 'merged');
    expect(engine.queue.single.state, SyncQueueState.error);
  });

  test('successful explicit upload conflict resolution clears its stale outbox item', () async {
    final local = _MemoryVault();
    final remote = _FakeWebDav()..put('note.md', 'base');
    final engine = SyncEngine(local: local, store: _MemoryStore(), remote: remote);
    await engine.synchronize();
    local.put('note.md', 'local');
    remote.put('note.md', 'remote');
    final conflict = (await engine.synchronizeFile('note.md')).conflicts.single;
    expect(engine.queue.single.state, SyncQueueState.error);
    await engine.resolve(conflict, ConflictResolution.merged,
      merged: Uint8List.fromList(utf8.encode('merged')));
    expect((await local.read('note.md'))?.text, 'merged');
    expect(engine.queue, isEmpty);
  });

}

class _NoSpace extends StorageCapacityService {
  @override
  Future<int?> availableBytes(String? path) async => 0;
}

class _UnknownSpace extends StorageCapacityService {
  @override
  Future<int?> availableBytes(String? path) async => null;
}

class _FailingWebDav extends _FakeWebDav {
  @override
  Future<String?> upload(
    String path,
    Uint8List bytes, {
    String? expectedEtag,
  }) async {
    throw DioException(
      requestOptions: RequestOptions(path: path),
      type: DioExceptionType.connectionError,
      error: 'offline',
    );
  }
}

class _FailingDeleteWebDav extends _FakeWebDav {
  @override
  Future<void> delete(String path, {String? expectedEtag}) async {
    throw DioException(
      requestOptions: RequestOptions(path: path),
      type: DioExceptionType.connectionError,
      error: 'offline',
    );
  }
}

class _MemoryVault implements VaultRepository {
  final Map<String, VaultDocument> _documents = {};

  void put(String path, String source) {
    _documents[path] = VaultDocument(
      path: path,
      bytes: Uint8List.fromList(utf8.encode(source)),
      modifiedAt: DateTime.now().toUtc(),
    );
  }

  @override
  Future<List<VaultDocument>> list() async => [..._documents.values];

  @override
  Future<VaultDocument?> read(String path) async => _documents[path];

  @override
  Future<void> write(VaultDocument document, {String? expectedEtag}) async {
    _documents[document.path] = document;
  }

  @override
  Future<void> delete(String path, {String? expectedEtag}) async {
    _documents.remove(path);
  }

  @override
  Future<void> move(String from, String to, {String? expectedEtag}) async {
    final document = _documents.remove(from)!;
    _documents[to] = VaultDocument(
      path: to,
      bytes: document.bytes,
      modifiedAt: document.modifiedAt,
      etag: document.etag,
    );
  }
}

class _DownloadRaceVault extends _MemoryVault implements ConditionalVaultRepository {
  bool raceNextWrite = false;
  void _editAtBoundary(String path) {
    if (raceNextWrite) {
      raceNextWrite = false;
      put(path, 'new local edit');
    }
  }

  @override
  Future<void> write(VaultDocument document, {String? expectedEtag}) async {
    _editAtBoundary(document.path);
    await super.write(document,expectedEtag:expectedEtag);
  }

  @override
  Future<bool> replaceIfUnchanged(VaultDocument document, String? expectedHash) async {
    _editAtBoundary(document.path);
    final current=await read(document.path);
    final hash=current==null?null:base64UrlEncode((await Sha256().hash(current.bytes)).bytes);
    if (hash!=expectedHash) return false;
    await super.write(document);
    return true;
  }

  @override
  Future<bool> deleteIfUnchanged(String path, String? expectedHash) async {
    final current=await read(path);
    final hash=current==null?null:base64UrlEncode((await Sha256().hash(current.bytes)).bytes);
    if (hash!=expectedHash) return false;
    await super.delete(path);
    return true;
  }
}

class _MetadataVault extends _MemoryVault implements MetadataVaultRepository {
  int reads = 0;
  int lists = 0;

  @override
  Future<List<VaultDocument>> list() async {
    lists++;
    return super.list();
  }

  @override
  Future<VaultDocument?> read(String path) async {
    reads++;
    return super.read(path);
  }

  @override
  Future<List<VaultFileMetadata>> listMetadata() async => [
    for (final document in _documents.values)
      VaultFileMetadata(
        path: document.path,
        size: document.bytes.length,
        contentHash: base64UrlEncode((await Sha256().hash(document.bytes)).bytes),
      ),
  ];
}

class _MemoryStore extends EncryptedObjectStore {
  final Map<String, Uint8List> _values = {};
  @override Future<Set<String>> keys()async=>_values.keys.toSet();

  @override
  Future<Uint8List?> read(String key) async => _values[key];

  @override
  Future<void> write(String key, Uint8List clearBytes) async {
    _values[key] = Uint8List.fromList(clearBytes);
  }

  @override
  Future<void> remove(String key) async {
    _values.remove(key);
  }
}

class _GatedOutboxStore extends _MemoryStore {
  final started = Completer<void>();
  final gate = Completer<void>();

  @override
  Future<Uint8List?> read(String key) async {
    if (key == '__sync_outbox_v1__') {
      if (!started.isCompleted) started.complete();
      await gate.future;
    }
    return super.read(key);
  }
}

class _DelayedInitialOutboxStore extends _MemoryStore {
  final started=Completer<void>();
  final gate=Completer<void>();
  @override
  Future<Uint8List?> read(String key) async {
    if (key=='__sync_outbox_v1__' && !gate.isCompleted) {
      if (!started.isCompleted) started.complete();
      await gate.future;
    }
    return super.read(key);
  }
}

class _FakeWebDav extends WebDavClient {
  _FakeWebDav()
    : super(
        WebDavCredentials(
          baseUrl: Uri.parse('https://example.test/vault/'),
          username: 'user',
          password: 'secret',
        ),
      );

  Completer<void>? listGate;
  Completer<void>? firstUploadGate;
  var listStarted = Completer<void>();
  final uploadStarted = Completer<void>();
  final List<Uint8List> uploads = [];
  final List<String> downloads = [];
  List<WebDavEntry> entries = const [];
  var quotaCalls = 0;
  int closeCalls = 0;

  @override
  void close() {
    closeCalls++;
    super.close();
  }
  final values = <String, Uint8List>{};
  final revisions = <String, int>{};
  bool withoutEtags = false;
  bool failAfterUpload = false;

  void put(String path, String value) {
    values[path] = Uint8List.fromList(utf8.encode(value));
    revisions[path] = (revisions[path] ?? 0) + 1;
  }

  @override
  Future<WebDavEntry?> entry(String path) async {
    final bytes = values[path];
    if (bytes == null) return null;
    final version = revisions[path] ?? 1;
    return WebDavEntry(
      path: path,
      isDirectory: false,
      modifiedAt: DateTime.utc(2026, 1, 1, 0, 0, version),
      size: bytes.length,
      etag: withoutEtags ? null : 'etag-$version',
    );
  }


  @override
  Future<List<WebDavEntry>> listTree({bool Function()? stopRequested}) async {
    if (!listStarted.isCompleted) listStarted.complete();
    await listGate?.future;
    return [...entries, for (final path in values.keys) (await entry(path))!];
  }

  @override
  Future<Uint8List> download(String path) async {
    downloads.add(path);
    return Uint8List.fromList(values[path] ?? Uint8List(1024));
  }

  @override
  Future<WebDavQuota> quota() async {
    quotaCalls++;
    return const WebDavQuota(availableBytes: 1 << 40, usedBytes: 0);
  }

  @override
  Future<String?> upload(
    String path,
    Uint8List bytes, {
    String? expectedEtag,
  }) async {
    uploads.add(Uint8List.fromList(bytes));
    if (!uploadStarted.isCompleted) uploadStarted.complete();
    if (uploads.length == 1) await firstUploadGate?.future;
    values[path] = Uint8List.fromList(bytes);
    revisions[path] = (revisions[path] ?? 0) + 1;
    if (failAfterUpload) {
      failAfterUpload = false;
      throw DioException(
        requestOptions: RequestOptions(path: path),
        type: DioExceptionType.connectionError,
      );
    }
    return (await entry(path))?.etag;
  }

  @override
  Future<void> createDirectory(String path) async {}

  @override
  Future<void> move(String from,String to,{String? expectedEtag}) async {
    final bytes=values.remove(from);
    if(bytes==null) throw StateError('missing source');
    values[to]=bytes;
    revisions[to]=(revisions[to]??0)+1;
  }

  @override
  Future<void> delete(String path, {String? expectedEtag}) async {
    values.remove(path);
  }
}

class _DirectoryRaceWebDav extends _FakeWebDav {
  String? racePath;
  int directoryCalls=0;
  @override
  Future<void> createDirectory(String path)async{
    directoryCalls++;
    final target=racePath;
    if(target!=null){racePath=null;put(target,'other device');}
  }
}

class _FailingQuarantineStore extends _MemoryStore {
  @override
  Future<void> write(String key,Uint8List bytes)async{
    if(key.startsWith('__sync_outbox_quarantine_v1__:'))throw StateError('storage failure');
    await super.write(key,bytes);
  }
}
