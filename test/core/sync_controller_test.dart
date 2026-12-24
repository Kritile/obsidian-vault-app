import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:pavel_vault/src/app/sync_controller.dart';
import 'package:pavel_vault/src/app/vault_controller.dart';
import 'package:pavel_vault/src/core/crypto/encrypted_object_store.dart';
import 'package:pavel_vault/src/core/sync/sync_engine.dart';
import 'package:pavel_vault/src/core/sync/sync_run_summary.dart';
import 'package:pavel_vault/src/core/sync/webdav_client.dart';
import 'package:pavel_vault/src/core/sync/webdav_profile.dart';
import 'package:pavel_vault/src/core/vault/vault_models.dart';
import 'package:pavel_vault/src/core/vault/vault_repository.dart';

void main() {
  test('single attachment policy actions reject a replaced vault store and do not write old profile', () async {
    final store=_MemoryStore(),remote=_GatedWebDav();
    final vault=_TestVault()..ready=true..store=store;
    final engine=SyncEngine(local:_EmptyVault(),store:store,remote:remote);
    final controller=SyncController(vault,engineFactory:(_,_)=>engine);
    controller.configure(WebDavProfile(id:'test',name:'Test',baseUrl:Uri.parse('https://example.test/'),
      username:'user',password:'secret'));
    addTearDown(()async{await controller.close();controller.dispose();});
    await controller.setAttachmentPinned('Assets/first.pdf',true);
    expect((await engine.readAttachmentPolicy()).pinnedPaths,{'Assets/first.pdf'});
    vault.store=_MemoryStore();
    await expectLater(controller.setAttachmentPinned('Assets/second.pdf',true),throwsStateError);
    await expectLater(controller.downloadAttachment('Assets/second.pdf'),throwsStateError);
    expect((await engine.readAttachmentPolicy()).pinnedPaths,{'Assets/first.pdf'});
    expect(remote.calls,0);
  });


  test('stale callback cannot target a newly configured attachment engine',()async{
    final oldStore=_MemoryStore(),newStore=_MemoryStore(),remote=_GatedWebDav();
    final vault=_TestVault()..ready=true..store=oldStore;
    final engines=<SyncEngine>[];
    final controller=SyncController(vault,engineFactory:(_,_) {
      final engine=SyncEngine(local:_EmptyVault(),store:vault.store,remote:remote);
      engines.add(engine);return engine;
    });
    final profile=WebDavProfile(id:'test',name:'Test',baseUrl:Uri.parse('https://example.test/'),username:'u',password:'s');
    controller.configure(profile);
    await controller.close();
    vault.store=newStore;
    controller.configure(profile);
    addTearDown(()async{await controller.close();controller.dispose();});
    await expectLater(controller.setAttachmentPinned('a.pdf',true,expectedStore:oldStore),throwsStateError);
    await expectLater(controller.downloadAttachment('a.pdf',expectedStore:oldStore),throwsStateError);
    expect((await engines.last.readAttachmentPolicy()).pinnedPaths,isEmpty);
    expect(remote.calls,0);
  });

  test('batch pins never write to a replaced profile store',()async{
    final store=_MemoryStore(),remote=_GatedWebDav();
    final vault=_TestVault()..ready=true..store=store;
    final engine=SyncEngine(local:_EmptyVault(),store:store,remote:remote);
    final controller=SyncController(vault,engineFactory:(_,_)=>engine);
    controller.configure(WebDavProfile(id:'test',name:'Test',baseUrl:Uri.parse('https://example.test/'),
      username:'user',password:'secret'));
    await controller.setAttachmentsPinned(['Assets/a.pdf'],true,expectedStore:store);
    expect((await engine.readAttachmentPolicy()).pinnedPaths,{'Assets/a.pdf'});
    vault.store=_MemoryStore();
    await expectLater(controller.setAttachmentsPinned(['Assets/b.pdf'],true,expectedStore:store),throwsStateError);
    expect((await engine.readAttachmentPolicy()).pinnedPaths,{'Assets/a.pdf'});
    expect(remote.calls,0);
    await controller.close();controller.dispose();
  });



  test('safe run history survives reopening a profile and never crosses to another profile',()async{
    final store=_MemoryStore();
    final first=SyncEngine(local:_EmptyVault(),store:store,remote:_GatedWebDav());
    final second=SyncEngine(local:_EmptyVault(),store:_MemoryStore(),remote:_GatedWebDav());
    final entry=SyncRunSummary(startedAt:DateTime.utc(2026),elapsed:Duration.zero,outcome:SyncRunOutcome.stopped);
    await Future.wait([first.recordRunSummary(entry),first.recordRunSummary(entry)]);
    expect(await first.readRunHistory(),hasLength(2));
    await first.close();
    final reopened=SyncEngine(local:_EmptyVault(),store:store,remote:_GatedWebDav());
    expect((await reopened.readRunHistory()).map((item)=>item.outcome),[SyncRunOutcome.stopped,SyncRunOutcome.stopped]);
    expect(await second.readRunHistory(),isEmpty);
    await reopened.clearRunHistory();
    expect(await reopened.readRunHistory(),isEmpty);
    await reopened.close();await second.close();
  });

  test('derived update failure is recorded as failure rather than successful synchronization',()async{
    final remote=_GatedWebDav(),store=_MemoryStore();
    final engine=SyncEngine(local:_EmptyVault(),store:store,remote:remote);
    final controller=SyncController(_TestVault()..ready=true,engineFactory:(_,_)=>engine);
    controller.configure(WebDavProfile(id:'test',name:'Test',baseUrl:Uri.parse('https://example.test/'),
      username:'user',password:'secret'));
    controller.onVaultChanged=()async=>throw StateError('private note contents');
    final work=controller.synchronize();
    await remote.firstStarted.future;remote.firstGate.complete();
    await work;
    final run=controller.recentSyncRuns.single;
    expect(run.outcome,SyncRunOutcome.failed);
    expect(run.safeText,isNot(contains('private')));
    expect((await engine.readRunHistory()).single.outcome,SyncRunOutcome.failed);
    await controller.clearRunHistory();
    expect(controller.recentSyncRuns,isEmpty);
    expect(await engine.readRunHistory(),isEmpty);
    await controller.close();controller.dispose();
  });

  test('cancelled directory traversal remains stopped and never marks sync successful',()async{
    final remote=_StopAwareWebDav();
    final engine=SyncEngine(local:_EmptyVault(),store:_MemoryStore(),remote:remote);
    final controller=SyncController(_TestVault()..ready=true,engineFactory:(_,_)=>engine);
    controller.configure(WebDavProfile(id:'test',name:'Test',baseUrl:Uri.parse('https://example.test/'),
      username:'user',password:'secret'));
    var completed=0;
    controller.onSynchronized=(_)async{completed++;};
    final work=controller.synchronize();
    await remote.firstStarted.future;
    controller.stopFullSync();remote.firstGate.complete();
    await work;
    expect(controller.lastFullSyncCancelled,isTrue);
    expect(controller.recentSyncRuns.single.outcome,SyncRunOutcome.stopped);
    expect(completed,0);
    expect(controller.error,isNull);
    await controller.close();controller.dispose();
  });

  test('stopped full sync does not mark last successful sync or trigger derived reports',()async{
    final vault=_TestVault()..ready=true;
    final remote=_GatedWebDav();
    final engine=SyncEngine(local:_EmptyVault(),store:_MemoryStore(),remote:remote);
    final controller=SyncController(vault,engineFactory:(_,_)=>engine);
    controller.configure(WebDavProfile(id:'test',name:'Test',baseUrl:Uri.parse('https://example.test/vault/'),
      username:'user',password:'secret'));
    var reports=0,lastSync=0;
    controller.onVaultChanged=()async{reports++;};
    controller.onSynchronized=(_)async{lastSync++;};
    final operation=controller.synchronize();
    await remote.firstStarted.future;
    expect(controller.fullSyncActive,isTrue);
    controller.stopFullSync();
    expect(controller.fullSyncStopping,isTrue);
    remote.firstGate.complete();
    await operation;
    expect(controller.busy,isFalse);
    expect(controller.fullSyncActive,isFalse);
    expect(controller.syncMessage,contains('Остановлено'));
    expect(controller.lastFullSyncCancelled,isTrue);
    expect(controller.recentSyncRuns.single.outcome,SyncRunOutcome.stopped);
    expect(reports,0);expect(lastSync,0);
    await controller.close();controller.dispose();
  });

  test('profile close immediately blocks new writes until a workspace is configured', () async {
    final vault = _RecordingVault()..ready=true;
    final controller = SyncController(vault);
    controller.configure(null);
    final closing=controller.close();
    await expectLater(controller.saveNote('Old.md','# Must not cross profile'),throwsA(isA<StateError>()));
    await closing;
    expect(vault.saved,isEmpty);
    await expectLater(controller.saveNote('StillClosed.md','# Must not write'),throwsA(isA<StateError>()));
    controller.configure(null);
    await controller.saveNote('New.md','# Safe');
    expect(vault.saved,['New.md']);
    controller.dispose();
  });

  test('busy remains true until every queued operation completes', () async {
    final vault = _TestVault()..ready = true;
    final remote = _GatedWebDav();
    final engine = SyncEngine(
      local: _EmptyVault(),
      store: _MemoryStore(),
      remote: remote,
    );
    final controller = SyncController(vault, engineFactory: (_, _) => engine);
    controller.configure(
      WebDavProfile(
        id: 'test',
        name: 'Test',
        baseUrl: Uri.parse('https://example.test/vault/'),
        username: 'user',
        password: 'secret',
      ),
    );

    final first = controller.synchronize();
    final second = controller.synchronize();
    expect(controller.busy, isTrue);

    await remote.firstStarted.future;
    remote.firstGate.complete();
    await remote.secondStarted.future;
    await Future<void>.delayed(Duration.zero);
    expect(controller.busy, isTrue);

    remote.secondGate.complete();
    await Future.wait([first, second]);
    expect(controller.busy, isFalse);
    expect(controller.recentSyncRuns.length,2);
    expect(controller.recentSyncRuns.every((entry)=>entry.outcome==SyncRunOutcome.completed),isTrue);
    controller.resetForProfile('Test profile');
    expect(controller.recentSyncRuns,isEmpty);
    await controller.close();
    controller.dispose();
  });

  test('disposing controller while an operation is in flight does not notify dead listeners', () async {
    final vault = _TestVault()..ready = true;
    final remote = _GatedWebDav();
    final engine = SyncEngine(local: _EmptyVault(), store: _MemoryStore(), remote: remote);
    final controller = SyncController(vault, engineFactory: (_, _) => engine);
    controller.configure(WebDavProfile(id: 'test', name: 'Test',
      baseUrl: Uri.parse('https://example.test/vault/'), username: 'user', password: 'secret'));
    final operation = controller.synchronize();
    await remote.firstStarted.future;
    controller.dispose();
    remote.firstGate.complete();
    await operation;
    await engine.close();
  });
}

class _RecordingVault extends VaultController {
  final saved=<String>[];
  @override
  Future<VaultDocument?> read(String path) async => null;
  @override
  Future<void> saveLocal(String path,String source) async { saved.add(path); }
}

class _TestVault extends VaultController {
  _TestVault(){store=_MemoryStore();}
  @override
  Future<void> refreshIndex() async {}
}

class _EmptyVault implements VaultRepository {
  @override
  Future<List<VaultDocument>> list() async => const [];

  @override
  Future<VaultDocument?> read(String path) async => null;

  @override
  Future<void> write(VaultDocument document, {String? expectedEtag}) async {}

  @override
  Future<void> delete(String path, {String? expectedEtag}) async {}

  @override
  Future<void> move(String from, String to, {String? expectedEtag}) async {}
}

class _MemoryStore extends EncryptedObjectStore {
  final Map<String, Uint8List> values = {};

  @override
  Future<Uint8List?> read(String key) async => values[key];

  @override
  Future<void> write(String key, Uint8List clearBytes) async {
    values[key] = Uint8List.fromList(clearBytes);
  }

  @override
  Future<void> remove(String key) async {
    values.remove(key);
  }
}

class _GatedWebDav extends WebDavClient {
  _GatedWebDav()
    : super(
        WebDavCredentials(
          baseUrl: Uri.parse('https://example.test/vault/'),
          username: 'user',
          password: 'secret',
        ),
      );

  final firstStarted = Completer<void>();
  final secondStarted = Completer<void>();
  final firstGate = Completer<void>();
  final secondGate = Completer<void>();
  var calls = 0;

  @override
  Future<List<WebDavEntry>> listTree({bool Function()? stopRequested}) async {
    calls++;
    if (calls == 1) {
      firstStarted.complete();
      await firstGate.future;
    } else {
      secondStarted.complete();
      await secondGate.future;
    }
    return const [];
  }
}

class _StopAwareWebDav extends _GatedWebDav {
  @override
  Future<List<WebDavEntry>> listTree({bool Function()? stopRequested})async{
    if(!firstStarted.isCompleted)firstStarted.complete();
    await firstGate.future;
    if(stopRequested?.call()==true)throw const WebDavListingCancelled();
    return const [];
  }
}
