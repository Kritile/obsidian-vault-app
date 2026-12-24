import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:pavel_vault/src/core/crypto/encrypted_object_store.dart';
import 'package:pavel_vault/src/core/cache/image_cache_service.dart';
import 'package:pavel_vault/src/core/sync/attachment_policy.dart';
import 'package:pavel_vault/src/core/sync/storage_capacity_service.dart';
import 'package:pavel_vault/src/core/sync/sync_engine.dart';
import 'package:pavel_vault/src/core/sync/sync_models.dart';
import 'package:pavel_vault/src/core/sync/webdav_client.dart';
import 'package:pavel_vault/src/core/vault/encrypted_cached_repository.dart';
import 'package:pavel_vault/src/core/vault/vault_models.dart';

void main() {

  test('batch pins validate atomically, retain other pins, and never download until explicit sync',()async{
    final fixture=await _Fixture.open();
    await fixture.engine.setAttachmentPolicy(const AttachmentPolicy(mode:AttachmentOfflineMode.onDemand,
      pinnedPaths:{'Assets/old.pdf'}));
    for(final path in ['Assets/old.pdf','Assets/a.pdf','Assets/b.jpg','Assets/other.pdf','Assets/extra.pdf']){
      fixture.remote.put(path,'fixture');
    }
    await Future.wait([
      fixture.engine.setAttachmentPinned('Assets/extra.pdf',true),
      fixture.engine.setAttachmentsPinned(['Assets/a.pdf','Assets/b.jpg','Assets/a.pdf'],true),
    ]);
    final expected={'Assets/old.pdf','Assets/a.pdf','Assets/b.jpg','Assets/extra.pdf'};
    expect((await fixture.engine.readAttachmentPolicy()).pinnedPaths,expected);
    await expectLater(fixture.engine.setAttachmentsPinned(['Assets/a.pdf','Notes/not-an-attachment.md'],false),throwsArgumentError);
    expect((await fixture.engine.readAttachmentPolicy()).pinnedPaths,expected);
    expect(fixture.remote.downloads,isEmpty);
    await fixture.engine.synchronize();
    expect(fixture.remote.downloads.toSet(),expected);
    expect(fixture.remote.uploads,isEmpty);
    expect(fixture.remote.deletes,isEmpty);
  });

  test('stopping a full sync at a safe batch boundary checkpoints completed files and resumes only remaining data',()async{
    final signal=SyncStopSignal(),remote=_StopRemote();
    for(var i=0;i<8;i++){remote.put('Notes/${i.toString().padLeft(2,'0')}.md','# Note $i');}
    remote.stop=signal;
    final fixture=await _Fixture.open(remote:remote);
    final partial=await fixture.engine.synchronize(stop:signal);
    expect(partial.cancelled,isTrue);
    expect(partial.downloaded,4);
    expect((await fixture.repo.list()).length,4);
    expect(remote.uploads,isEmpty);
    expect(remote.deletes,isEmpty);
    remote.stop=null;remote.downloads.clear();
    final rest=await fixture.engine.synchronize();
    expect(rest.cancelled,isFalse);
    expect(rest.downloaded,4);
    expect(remote.downloads.toSet(),{'Notes/04.md','Notes/05.md','Notes/06.md','Notes/07.md'});
    expect((await fixture.repo.list()).length,8);
  });
  test('already requested stop does not fetch files or mutate queue',()async{
    final fixture=await _Fixture.open();
    fixture.remote.put('Notes/a.md','# A');
    final signal=SyncStopSignal()..request();
    final result=await fixture.engine.synchronize(stop:signal);
    expect(result.cancelled,isTrue);
    expect(fixture.remote.downloads,isEmpty);
    expect((await fixture.repo.list()).isEmpty,isTrue);
  });


  test('local note created while a prefetch is in flight is never overwritten', () async {
    final fixture=await _Fixture.open();
    fixture.remote.put('Notes/a.md','# remote A');
    fixture.remote.put('Notes/b.md','# remote B');
    fixture.remote.gate=Completer<void>();
    final operation=fixture.engine.synchronize();
    await fixture.remote.started.future;
    await fixture.repo.write(VaultDocument(path:'Notes/b.md',
      bytes:Uint8List.fromList(utf8.encode('# local B')),modifiedAt:DateTime.utc(2026,12,24)));
    fixture.remote.gate!.complete();
    final result=await operation;
    expect((await fixture.repo.read('Notes/b.md'))?.text,'# local B');
    expect(result.conflicts.single.path,'Notes/b.md');
    expect(fixture.remote.uploads,isEmpty);
    expect(fixture.remote.deletes,isEmpty);
  });
  test('a failed small prefetch is drained and can be retried without an upload', () async {
    final fixture=await _Fixture.open();
    fixture.remote.put('Notes/a.md','# A');
    fixture.remote.put('Notes/b.md','# B');
    fixture.remote.failPath='Notes/a.md';
    await expectLater(fixture.engine.synchronize(),throwsStateError);
    expect(fixture.remote.downloads.toSet(),{'Notes/a.md','Notes/b.md'});
    expect(fixture.remote.uploads,isEmpty);
    fixture.remote.failPath=null;
    final result=await fixture.engine.synchronize();
    expect(result.downloaded,2);
    expect((await fixture.repo.read('Notes/a.md'))?.text,'# A');
    expect((await fixture.repo.read('Notes/b.md'))?.text,'# B');
    expect(fixture.remote.uploads,isEmpty);
  });


  test('initial sync overlaps at most four small Markdown downloads without fetching deferred attachments', () async {
    final fixture=await _Fixture.open();
    await fixture.engine.setAttachmentPolicy(const AttachmentPolicy(mode:AttachmentOfflineMode.onDemand));
    for(var i=0;i<8;i++){fixture.remote.put('Notes/${i.toString().padLeft(2,'0')}.md','# Note $i');}
    fixture.remote.put('Assets/large.pdf','deferred');
    fixture.remote.gate=Completer<void>();
    final operation=fixture.engine.synchronize();
    await fixture.remote.started.future;
    await Future<void>.delayed(Duration.zero);
    final concurrent=fixture.remote.downloads.length;
    fixture.remote.gate!.complete();
    final result=await operation;
    expect(concurrent,greaterThan(1));
    expect(concurrent,lessThanOrEqualTo(4));
    expect(result.downloaded,8);
    expect(result.deferredAttachments,1);
    expect(fixture.remote.downloads.toSet().length,8);
    expect(fixture.remote.downloads,isNot(contains('Assets/large.pdf')));
    expect(fixture.remote.uploads,isEmpty);
    expect(fixture.remote.deletes,isEmpty);
    for(var i=0;i<8;i++){expect((await fixture.repo.read('Notes/${i.toString().padLeft(2,'0')}.md'))?.text,'# Note $i');}
  });

  test('policy is opt-in, protects structured files and folder boundaries', () {
    const defaultPolicy = AttachmentPolicy();
    expect(defaultPolicy.shouldDownload('Assets/book.pdf'), isTrue);
    const hybrid = AttachmentPolicy(
      mode: AttachmentOfflineMode.hybrid,
      offlineFolders: {'Assets/Plants'},
      pinnedPaths: {'Books/book.pdf'},
    );
    final policy = AttachmentPolicy.decode(hybrid.encode());
    expect(policy.shouldDownload('Assets/Plants/image.png'), isTrue);
    expect(policy.shouldDownload('Assets/Plants2/image.png'), isFalse);
    expect(policy.shouldDownload('Books/book.pdf'), isTrue);
    expect(
      policy.pin('Books/book.pdf', false).shouldDownload('Books/book.pdf'),
      isFalse,
    );
    expect(
      policy.pin('Books/other.pdf', true).shouldDownload('Books/other.pdf'),
      isTrue,
    );
    for (final path in [
      'Daily/file.MD',
      'Areas/views.base',
      'Areas/Echo Mini.json',
      'data.txt',
      '.pavel-vault/report.pdf',
    ]) {
      expect(policy.shouldDownload(path), isTrue);
    }
    expect(AttachmentPolicy.isAttachment('../a.pdf'), isFalse);
    expect(AttachmentPolicy.isAttachment('/a.pdf'), isFalse);
  });

  test(
    'embedded images request explicit hydration and reject ambiguous paths',
    () async {
      final fixture = await _Fixture.open();
      await fixture.engine.setAttachmentPolicy(
        const AttachmentPolicy(mode: AttachmentOfflineMode.onDemand),
      );
      fixture.remote.put('a/photo.jpg', 'a');
      fixture.remote.put('b/photo.jpg', 'b');
      await fixture.engine.synchronize();
      final cache = ImageCacheService(
        store: fixture.store,
        vault: fixture.repo,
      );
      await cache.initialize();
      final exact = await cache.loadWithDeferred(
        'photo.jpg',
        notePath: 'a/note.md',
      );
      expect(exact.bytes, isNull);
      expect(exact.deferredPath, 'a/photo.jpg');
      final ambiguous = await cache.loadWithDeferred(
        'photo.jpg',
        notePath: 'c/note.md',
      );
      expect(ambiguous.deferredPath, isNull);
      expect(fixture.remote.downloads, isEmpty);
      await fixture.engine.downloadAttachment('a/photo.jpg');
      final cached = await cache.loadWithDeferred(
        'photo.jpg',
        notePath: 'a/note.md',
      );
      expect(utf8.decode(cached.bytes!), 'a');
      expect(cached.deferredPath, isNull);
    },
  );

  test(
    'recovery cannot upload local internal metadata or watch credentials',
    () async {
      final store = _MemoryStore();
      const internal = [
        '__vellum_life_log_settings_v1__',
        '__vellum_life_device_v1__',
        '__vellum_watch_pair_v1__',
        '__vellum_watch_token_v1__',
        '__vellum_watch_receipt_v1__abc',
        '__vellum_health_v1__',
        '__attachment_offline_policy_v1__',
      ];
      const legitimate = [
        '__vellum_watch_notes.md',
        'Daily/__vellum_life_log_note.md',
      ];
      for (final name in [...internal, ...legitimate]) {
        store.bytes[name] = Uint8List.fromList(utf8.encode('fixture'));
      }
      // A previous release might already have admitted local keys to its
      // manifest: recovery removes only their cataloguing, retaining bytes.
      store.bytes['__manifest__'] = Uint8List.fromList(
        utf8.encode(
          jsonEncode({
            for (final name in [...internal, ...legitimate])
              name: {'modifiedAt': '2026-01-01T00:00:00Z', 'hash': null},
          }),
        ),
      );
      final fixture = await _Fixture.open(store: store);
      expect(
        (await fixture.repo.listMetadata()).map((m) => m.path).toSet(),
        legitimate.toSet(),
      );
      expect(store.bytes.keys, containsAll(internal));
      await fixture.engine.synchronize();
      expect(fixture.remote.uploads.toSet(), legitimate.toSet());
      await expectLater(
        fixture.engine.synchronizeFile(internal[3]),
        throwsArgumentError,
      );
      expect(fixture.remote.uploads, isNot(contains(internal[3])));
    },
  );

  test(
    'hybrid mode downloads chosen folder and pinned attachments only',
    () async {
      final fixture = await _Fixture.open();
      await fixture.engine.setAttachmentPolicy(
        const AttachmentPolicy(
          mode: AttachmentOfflineMode.hybrid,
          offlineFolders: {'Assets/Plants'},
          pinnedPaths: {'Books/reference.pdf'},
        ),
      );
      fixture.remote.put('Assets/Plants/photo.jpg', 'plant');
      fixture.remote.put('Assets/Plants2/other.jpg', 'other');
      fixture.remote.put('Books/reference.pdf', 'pinned');
      fixture.remote.put('Music/track.mp3', 'music');
      fixture.remote.put('Daily/today.md', '# today');
      final result = await fixture.engine.synchronize();
      expect(result.downloaded, 3);
      expect(result.deferredAttachments, 2);
      expect(fixture.remote.downloads.toSet(), {
        'Assets/Plants/photo.jpg',
        'Books/reference.pdf',
        'Daily/today.md',
      });
      final available = (await fixture.repo.listMetadata())
          .where((m) => !m.remoteOnly)
          .map((m) => m.path)
          .toSet();
      expect(available, fixture.remote.downloads.toSet());
    },
  );

  test('default performs full offline download', () async {
    final fixture = await _Fixture.open();
    fixture.remote.put('Assets/book.pdf', 'book');
    final result = await fixture.engine.synchronize();
    expect(result.downloaded, 1);
    expect(result.deferredAttachments, 0);
    expect((await fixture.repo.read('Assets/book.pdf'))?.text, 'book');
  });

  test(
    'deferred files have metadata but no payload, survive restart',
    () async {
      final fixture = await _Fixture.open();
      await fixture.engine.setAttachmentPolicy(
        const AttachmentPolicy(mode: AttachmentOfflineMode.onDemand),
      );
      fixture.remote.put('Notes/welcome.md', '# Hello');
      fixture.remote.put('Assets/book.pdf', 'book');
      fixture.remote.put('Catalog/Echo Mini.json', '{}');
      final result = await fixture.engine.synchronize();
      expect(result.deferredAttachments, 1);
      expect(result.downloaded, 2);
      expect(fixture.remote.downloads, isNot(contains('Assets/book.pdf')));
      expect(await fixture.repo.read('Assets/book.pdf'), isNull);
      expect(
        await fixture.repo.listMetadata(),
        contains(
          predicate<VaultFileMetadata>(
            (m) => m.path == 'Assets/book.pdf' && m.remoteOnly,
          ),
        ),
      );
      expect(fixture.store.bytes.containsKey('Assets/book.pdf'), isFalse);
      expect(
        fixture.store.bytes.containsKey('__base__:Assets/book.pdf'),
        isFalse,
      );
      await fixture.engine.close();
      final restarted = await _Fixture.open(
        store: fixture.store,
        remote: fixture.remote,
      );
      await restarted.repo.verifyIntegrity();
      expect(
        (await restarted.engine.readAttachmentPolicy()).mode,
        AttachmentOfflineMode.onDemand,
      );
      expect(await restarted.repo.read('Assets/book.pdf'), isNull);
      expect(
        await restarted.repo.listMetadata(),
        contains(
          predicate<VaultFileMetadata>(
            (m) => m.path == 'Assets/book.pdf' && m.remoteOnly,
          ),
        ),
      );
      final downloaded = await restarted.engine.downloadAttachment(
        'Assets/book.pdf',
        pin: true,
      );
      expect(downloaded.text, 'book');
      expect(
        (await restarted.engine.readAttachmentPolicy()).pinnedPaths,
        contains('Assets/book.pdf'),
      );
      expect(
        await restarted.repo.listMetadata(),
        contains(
          predicate<VaultFileMetadata>(
            (m) => m.path == 'Assets/book.pdf' && !m.remoteOnly,
          ),
        ),
      );
      await restarted.engine.setAttachmentPinned('Assets/book.pdf', false);
      expect((await restarted.repo.read('Assets/book.pdf'))?.text, 'book');
      expect(restarted.remote.uploads, isEmpty);
      expect(restarted.remote.deletes, isEmpty);
    },
  );

  test(
    'switching policy preserves local payload and still detects real changes',
    () async {
      final fixture = await _Fixture.open();
      fixture.remote.put('Assets/existing.jpg', 'before');
      await fixture.engine.synchronize();
      await fixture.engine.setAttachmentPolicy(
        const AttachmentPolicy(mode: AttachmentOfflineMode.onDemand),
      );
      fixture.remote.put('Assets/existing.jpg', 'after');
      fixture.remote.put('Assets/new.jpg', 'new');
      final result = await fixture.engine.synchronize();
      expect(result.downloaded, 1);
      expect(result.deferredAttachments, 1);
      expect((await fixture.repo.read('Assets/existing.jpg'))?.text, 'after');
      fixture.remote.values.remove('Assets/existing.jpg');
      fixture.remote.values.remove('Assets/new.jpg');
      final again = await fixture.engine.synchronize();
      expect(again.conflicts.single.path, 'Assets/existing.jpg');
      expect((await fixture.repo.read('Assets/existing.jpg'))?.text, 'after');
      expect(
        (await fixture.repo.listMetadata()).map((m) => m.path),
        isNot(contains('Assets/new.jpg')),
      );
      expect(fixture.remote.deletes, isEmpty);
      expect(fixture.remote.uploads, isEmpty);
    },
  );

  test(
    'returning to full hydrates placeholders; no empty-file upload',
    () async {
      final fixture = await _Fixture.open();
      await fixture.engine.setAttachmentPolicy(
        const AttachmentPolicy(mode: AttachmentOfflineMode.onDemand),
      );
      fixture.remote.put('assets/photo.jpg', 'image');
      await fixture.engine.synchronize();
      await fixture.engine.setAttachmentPolicy(const AttachmentPolicy());
      expect((await fixture.engine.synchronize()).downloaded, 1);
      expect((await fixture.repo.read('assets/photo.jpg'))?.text, 'image');
      expect(fixture.remote.uploads, isEmpty);
      expect(fixture.remote.deletes, isEmpty);
    },
  );

  test(
    'deferred files are excluded from capacity estimate; explicit download checks space',
    () async {
      final fixture = await _Fixture.open(capacity: const _NoSpace());
      await fixture.engine.setAttachmentPolicy(
        const AttachmentPolicy(mode: AttachmentOfflineMode.onDemand),
      );
      fixture.remote.put('assets/book.pdf', 'large');
      expect((await fixture.engine.synchronize()).deferredAttachments, 1);
      await expectLater(
        fixture.engine.downloadAttachment('assets/book.pdf'),
        throwsA(isA<InsufficientSpaceException>()),
      );
      expect(fixture.remote.downloads, isEmpty);
    },
  );

  test(
    'an interrupted hydration restores real bytes instead of hiding them',
    () async {
      final fixture = await _Fixture.open();
      await fixture.engine.setAttachmentPolicy(
        const AttachmentPolicy(mode: AttachmentOfflineMode.onDemand),
      );
      fixture.remote.put('assets/file.jpg', 'remote');
      await fixture.engine.synchronize();
      fixture.store.bytes['assets/file.jpg'] = Uint8List.fromList(
        utf8.encode('local'),
      );
      final restarted = await _Fixture.open(
        store: fixture.store,
        remote: fixture.remote,
      );
      expect((await restarted.repo.read('assets/file.jpg'))?.text, 'local');
      expect((await restarted.repo.listMetadata()).single.remoteOnly, isFalse);
      expect(
        (await restarted.engine.synchronize()).conflicts.single.path,
        'assets/file.jpg',
      );
      expect(fixture.remote.uploads, isEmpty);
    },
  );

  test('concurrent local write during deferred GET is retained', () async {
    final fixture = await _Fixture.open();
    await fixture.engine.setAttachmentPolicy(
      const AttachmentPolicy(mode: AttachmentOfflineMode.onDemand),
    );
    fixture.remote.put('assets/image.jpg', 'remote');
    await fixture.engine.synchronize();
    fixture.remote.gate = Completer<void>();
    final loading = fixture.engine.downloadAttachment('assets/image.jpg');
    await fixture.remote.started.future;
    await fixture.repo.write(
      VaultDocument(
        path: 'assets/image.jpg',
        bytes: Uint8List.fromList(utf8.encode('local edit')),
        modifiedAt: DateTime.utc(2026, 12, 1),
      ),
    );
    fixture.remote.gate!.complete();
    expect((await loading).text, 'local edit');
    expect((await fixture.repo.read('assets/image.jpg'))?.text, 'local edit');
    expect(
      fixture.store.bytes.containsKey('__base__:assets/image.jpg'),
      isFalse,
    );
  });
}

class _Fixture {
  _Fixture(this.store, this.remote, this.repo, this.engine);
  final _MemoryStore store;
  final _Remote remote;
  final EncryptedCachedRepository repo;
  final SyncEngine engine;

  static Future<_Fixture> open({
    _MemoryStore? store,
    _Remote? remote,
    StorageCapacityService capacity = const _UnknownSpace(),
  }) async {
    final memory = store ?? _MemoryStore();
    final server = remote ?? _Remote();
    final repo = EncryptedCachedRepository(memory);
    await repo.initialize();
    return _Fixture(
      memory,
      server,
      repo,
      SyncEngine(
        local: repo,
        store: memory,
        remote: server,
        capacity: capacity,
      ),
    );
  }
}

class _UnknownSpace extends StorageCapacityService {
  const _UnknownSpace();
  @override
  Future<int?> availableBytes(String? path) async => null;
}

class _NoSpace extends StorageCapacityService {
  const _NoSpace();
  @override
  Future<int?> availableBytes(String? path) async => 0;
}

class _MemoryStore extends EncryptedObjectStore {
  final Map<String, Uint8List> bytes = {};
  @override
  Future<void> initialize() async {}
  @override
  Future<Uint8List?> read(String key) async => bytes[key];
  @override
  Future<void> write(String key, Uint8List clearBytes) async {
    bytes[key] = Uint8List.fromList(clearBytes);
  }

  @override
  Future<void> remove(String key) async {
    bytes.remove(key);
  }

  @override
  Future<Set<String>> keys() async => bytes.keys.toSet();
  @override
  Future<DateTime?> lastModified(String key) async => DateTime.utc(2026, 1, 1);
}

class _Remote extends WebDavClient {
  _Remote()
    : super(
        WebDavCredentials(
          baseUrl: Uri.parse('https://example.test/'),
          username: 'test',
          password: 'test',
        ),
      );
  final values = <String, Uint8List>{};
  final revisions = <String, int>{};
  final downloads = <String>[];
  final uploads = <String>[];
  final deletes = <String>[];
  final started = Completer<void>();
  Completer<void>? gate;
  String? failPath;

  void put(String path, String value) {
    values[path] = Uint8List.fromList(utf8.encode(value));
    revisions[path] = (revisions[path] ?? 0) + 1;
  }

  @override
  Future<WebDavEntry?> entry(String path) async {
    final bytes = values[path];
    if (bytes == null) return null;
    return WebDavEntry(
      path: path,
      isDirectory: false,
      modifiedAt: DateTime.utc(2026, 1, 1, 0, 0, revisions[path] ?? 1),
      size: bytes.length,
      etag: 'etag-${revisions[path]}',
    );
  }

  @override
  Future<List<WebDavEntry>> listTree({bool Function()? stopRequested}) async => [
    for (final path in values.keys) (await entry(path))!,
  ];
  @override
  Future<Uint8List> download(String path) async {
    downloads.add(path);
    if (!started.isCompleted) started.complete();
    await gate?.future;
    if (path == failPath) throw StateError('Test download failure');
    return Uint8List.fromList(values[path]!);
  }

  @override
  Future<WebDavQuota> quota() async =>
      const WebDavQuota(availableBytes: 1 << 30);
  @override
  Future<String?> upload(
    String path,
    Uint8List bytes, {
    String? expectedEtag,
  }) async {
    uploads.add(path);
    values[path] = bytes;
    revisions[path] = (revisions[path] ?? 0) + 1;
    return (await entry(path))?.etag;
  }

  @override
  Future<void> delete(String path, {String? expectedEtag}) async {
    deletes.add(path);
    values.remove(path);
  }

  @override
  Future<void> createDirectory(String path) async {}
}

class _StopRemote extends _Remote {
  SyncStopSignal? stop;
  @override
  Future<Uint8List> download(String path)async{
    if(path=='Notes/04.md')stop?.request();
    return super.download(path);
  }
}
