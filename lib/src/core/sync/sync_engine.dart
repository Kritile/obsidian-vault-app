// Named public constructor arguments intentionally initialize private fields.
// ignore_for_file: prefer_initializing_formals

import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:dio/dio.dart';

import '../crypto/encrypted_object_store.dart';
import '../vault/vault_models.dart';
import '../vault/vault_repository.dart';
import 'sync_models.dart';
import 'sync_run_summary.dart';
import 'sync_history_codec.dart';
import 'attachment_policy.dart';
import 'storage_capacity_service.dart';
import 'webdav_client.dart';
import '../../shared/app_log.dart';

class SyncEngine {
  SyncEngine({
    required VaultRepository local,
    required EncryptedObjectStore store,
    required WebDavClient remote,
    bool ownsRemote = true,
    void Function(SyncProgress progress)? onProgress,
    void Function(List<SyncQueueEntry> entries)? onQueueChanged,
    StorageCapacityService capacity = const StorageCapacityService(),
  }) : _local = local,
       _store = store,
       _remote = remote,
       _ownsRemote = ownsRemote,
       _onProgress = onProgress,
       onQueueChanged = onQueueChanged,
       _capacity = capacity;

  static const _stateKey = '__sync_state__';
  static const _outboxKey = '__sync_outbox_v1__';
  final VaultRepository _local;
  final EncryptedObjectStore _store;
  final WebDavClient _remote;
  final bool _ownsRemote;
  final StorageCapacityService _capacity;
  final void Function(SyncProgress progress)? _onProgress;
  void Function(List<SyncQueueEntry> entries)? onQueueChanged;
  final _sha256 = Sha256();
  final Queue<_QueueEntry> _operations = Queue<_QueueEntry>();
  final Map<String, _FileQueueEntry> _pendingFiles = {};
  String? _activeFilePath;
  final Map<String, SyncQueueEntry> _outbox = {};
  int _outboxQuarantineCount=0;
  int get outboxQuarantineCount=>_outboxQuarantineCount;
  Future<void>? _outboxLoad;
  Future<void> _outboxWrite = Future.value();
  bool _draining = false;
  bool _closed = false;
  Completer<void>? _idleCompleter;
  Future<void>? _closeFuture;

  Future<void> _historyTail=Future.value();
  Future<T> _historyOperation<T>(Future<T> Function() task){
    if(_closed)return Future.error(_closedError());
    final operation=_historyTail.then((_)=>task());
    _historyTail=operation.then<void>((_){},onError:(Object _,StackTrace _){});
    return operation;
  }
  Future<List<SyncRunSummary>> _readRunHistory() async {
    try { return SyncHistoryCodec.decode(await _store.read(safeSyncHistoryKey)); }
    catch(_) { return const []; }
  }
  Future<List<SyncRunSummary>> readRunHistory()=>_historyOperation(_readRunHistory);
  Future<List<SyncRunSummary>> recordRunSummary(SyncRunSummary summary)=>_historyOperation(()async{
    final old=await _readRunHistory();
    final bytes=SyncHistoryCodec.encode([summary,...old]);
    await _store.write(safeSyncHistoryKey,bytes);
    return SyncHistoryCodec.decode(bytes);
  });
  Future<void> clearRunHistory()=>_historyOperation(()=>_store.remove(safeSyncHistoryKey));

  Future<SyncResult> synchronize({SyncStopSignal? stop}) {
    if (_closed) return Future.error(_closedError());
    final operation = _QueuedOperation<SyncResult>(()=>_synchronize(stop));
    _enqueue(operation);
    return operation.future;
  }

  Future<AttachmentPolicy> readAttachmentPolicy() async {
    try {
      final bytes = await _store.read(AttachmentPolicy.storeKey);
      return bytes == null
          ? const AttachmentPolicy()
          : AttachmentPolicy.decode(bytes);
    } catch (error) {
      // Fail open to the original fully offline behavior, not to eviction.
      AppLog.warning('Sync', 'Не удалось прочитать политику вложений: $error');
      return const AttachmentPolicy();
    }
  }

  Future<void> setAttachmentPolicy(AttachmentPolicy policy) {
    if (_closed) return Future.error(_closedError());
    final operation = _QueuedOperation<void>(() async {
      final bytes = policy.encode();
      AttachmentPolicy.decode(bytes); // Reject invalid paths before persisting.
      await _store.write(AttachmentPolicy.storeKey, bytes);
    });
    _enqueue(operation);
    return operation.future;
  }

  Future<void> setAttachmentsPinned(Iterable<String> paths,bool pinned){
    if(_closed)return Future.error(_closedError());
    final selected=Set<String>.of(paths);
    if(!selected.every(AttachmentPolicy.isAttachment))return Future.error(ArgumentError('Некорректный выбор вложений'));
    if(selected.isEmpty)return Future.value();
    final operation=_QueuedOperation<void>(()async{
      final next=(await readAttachmentPolicy()).pinMany(selected,pinned);
      await _store.write(AttachmentPolicy.storeKey,next.encode());
    });
    _enqueue(operation);
    return operation.future;
  }

  Future<void> setAttachmentPinned(String path, bool pinned) {
    if (_closed) return Future.error(_closedError());
    final operation = _QueuedOperation<void>(() async {
      final policy = (await readAttachmentPolicy()).pin(path, pinned);
      await _store.write(AttachmentPolicy.storeKey, policy.encode());
    });
    _enqueue(operation);
    return operation.future;
  }

  /// Materialize a catalogue attachment; never uses upload/delete operations.
  /// If a concurrent local edit exists, keep it and let ordinary sync reconcile.
  Future<VaultDocument> downloadAttachment(String path, {bool pin = false}) {
    if (_closed) return Future.error(_closedError());
    if (_ignored(path) || !AttachmentPolicy.isAttachment(path)) {
      return Future.error(
        ArgumentError.value(path, 'path', 'Not an attachment'),
      );
    }
    final operation = _QueuedOperation<VaultDocument>(() async {
      await _loadOutbox();
      if (_outbox[path]?.kind == SyncOperationKind.delete ||
          _outbox[path]?.kind == SyncOperationKind.move) {
        throw StateError('Для вложения ожидает синхронизации другая операция');
      }
      if (pin) {
        final policy = (await readAttachmentPolicy()).pin(path, true);
        await _store.write(AttachmentPolicy.storeKey, policy.encode());
      }
      final existing = await _local.read(path);
      if (existing != null) return existing;
      _progress('Загрузка вложения $path', completed: 0, total: 1);
      final entry = await _remote.entry(path);
      if (entry == null || entry.isDirectory) {
        throw StateError('Вложение не найдено в WebDAV: $path');
      }
      await _checkHydrationSpace(entry.sizeKnown ? entry.size : 0);
      final bytes = await _remote.download(path);
      await _checkHydrationSpace(bytes.length);
      final document = VaultDocument(
        path: path,
        bytes: bytes,
        modifiedAt: entry.modifiedAt,
        etag: entry.etag,
      );
      if (_outbox[path]?.kind == SyncOperationKind.delete ||
          _outbox[path]?.kind == SyncOperationKind.move) {
        throw StateError('Для вложения ожидает синхронизации другая операция');
      }
      final repo = _local;
      final bool accepted;
      if (repo is RemoteCatalogueVaultRepository) {
        accepted = await (repo as RemoteCatalogueVaultRepository)
            .hydrateIfMissing(document);
      } else {
        accepted = await _local.read(path) == null;
        if (accepted) await _local.write(document);
      }
      if (accepted) {
        final state = await _loadState();
        await _record(path, bytes, entry.etag, state, entry: entry);
        await _saveState(state);
      }
      _progress('Вложение доступно офлайн', completed: 1, total: 1);
      final hydrated = await _local.read(path);
      if (hydrated == null) throw StateError('Не удалось сохранить вложение');
      return hydrated;
    });
    _enqueue(operation);
    return operation.future;
  }

  Future<void> _checkHydrationSpace(int size) async {
    if (size <= 0) return;
    final required = size * 2 + 64 * 1024 * 1024;
    final available = await _capacity.availableBytes(_store.rootPath);
    if (available != null && available < required) {
      throw InsufficientSpaceException(
        requiredBytes: required,
        availableBytes: available,
        location: 'устройство',
      );
    }
  }

  Future<SyncResult> synchronizeFile(String path) {
    if (_closed) return Future.error(_closedError());
    if (isInternalVaultStoreKey(path)) {
      return Future.error(ArgumentError('Internal vault key'));
    }
    final pending = _pendingFiles[path];
    if (pending?.kind == SyncOperationKind.upload) return pending!.future;
    if (_outbox[path]?.kind == SyncOperationKind.move) {
      return Future.error(StateError('Сначала завершите перемещение заметки'));
    }
    // A note recreated before a queued delete starts should be uploaded.
    if (pending != null) pending.superseded = true;
    _outbox[path] = SyncQueueEntry(
      path: path,
      state: SyncQueueState.waiting,
      updatedAt: DateTime.now().toUtc(),
    );
    _emitQueue();
    _persistQueueInBackground();
    final operation = _FileQueueEntry(path, () => _runTrackedFile(path));
    _pendingFiles[path] = operation;
    _enqueue(operation);
    return operation.future;
  }

  Future<SyncResult> synchronizeMove(String from, String to) {
    if (_closed) return Future.error(_closedError());
    if (isInternalVaultStoreKey(from) || isInternalVaultStoreKey(to)) {
      return Future.error(ArgumentError('Internal vault key'));
    }
    final pending = _pendingFiles[from];
    if (pending?.kind == SyncOperationKind.move && pending?.destinationPath == to) {
      return pending!.future;
    }
    if (_outbox[from]?.kind == SyncOperationKind.move) {
      return Future.error(StateError('Сначала завершите предыдущее перемещение'));
    }
    if (pending != null) pending.superseded = true;
    _outbox[from] = SyncQueueEntry(
      path: from,
      destinationPath: to,
      kind: SyncOperationKind.move,
      state: SyncQueueState.waiting,
      updatedAt: DateTime.now().toUtc(),
    );
    _emitQueue();
    _persistQueueInBackground();
    final operation = _FileQueueEntry(from, () => _runTrackedMove(from, to), kind: SyncOperationKind.move, destinationPath: to);
    _pendingFiles[from] = operation;
    _enqueue(operation);
    return operation.future;
  }

  Future<SyncResult> synchronizeDelete(String path) {
    if (_closed) return Future.error(_closedError());
    if (isInternalVaultStoreKey(path)) {
      return Future.error(ArgumentError('Internal vault key'));
    }
    final pending = _pendingFiles[path];
    if (pending?.kind == SyncOperationKind.delete) return pending!.future;
    if (_outbox[path]?.kind == SyncOperationKind.move) {
      return Future.error(StateError('Сначала завершите перемещение заметки'));
    }
    if (pending != null) pending.superseded = true;
    _outbox[path] = SyncQueueEntry(
      path: path,
      kind: SyncOperationKind.delete,
      state: SyncQueueState.waiting,
      updatedAt: DateTime.now().toUtc(),
    );
    _emitQueue();
    _persistQueueInBackground();
    final operation = _FileQueueEntry(path, () => _runTrackedDelete(path), kind: SyncOperationKind.delete);
    _pendingFiles[path] = operation;
    _enqueue(operation);
    return operation.future;
  }

  List<SyncQueueEntry> get queue => _orderedOutbox();

  /// Wait only for encrypted queue persistence, not remote network work.
  Future<void> persistPending() async {
    if (_closed) throw _closedError();
    await _loadOutbox();
    await _saveOutbox();
  }

  Future<void> restorePending() async {
    if (_closed) return;
    await _loadOutbox();
    if (_closed) return;
    for (final entry in [..._outbox.values]) {
      if ((entry.state == SyncQueueState.waiting || entry.retryable) &&
          !_pendingFiles.containsKey(entry.path) && _activeFilePath != entry.path) {
        final operation = _FileQueueEntry(
          entry.path,
          () =>
              entry.kind == SyncOperationKind.move &&
                  entry.destinationPath != null
              ? _runTrackedMove(entry.path, entry.destinationPath!)
              : entry.kind == SyncOperationKind.delete
              ? _runTrackedDelete(entry.path)
              : _runTrackedFile(entry.path),
          kind: entry.kind, destinationPath: entry.destinationPath,
        );
        _pendingFiles[entry.path] = operation;
        _enqueue(operation);
        unawaited(operation.future.then<void>((_) {}, onError: (_, _) {}));
      }
    }
  }

  Future<void> retry(String path) async {
    if (_closed) throw _closedError();
    await _loadOutbox();
    if (_closed) return;
    final current = _outbox[path];
    if (current == null || _pendingFiles.containsKey(path) || _activeFilePath == path) return;
    _outbox[path] = current.copyWith(
      state: SyncQueueState.waiting,
      clearError: true,
      updatedAt: DateTime.now().toUtc(),
    );
    await _saveOutbox();
    if (_closed) return; // remains persisted for the next engine
    final operation = _FileQueueEntry(
      path,
      () =>
          current.kind == SyncOperationKind.move &&
              current.destinationPath != null
          ? _runTrackedMove(path, current.destinationPath!)
          : current.kind == SyncOperationKind.delete
          ? _runTrackedDelete(path)
          : _runTrackedFile(path),
      kind: current.kind, destinationPath: current.destinationPath,
    );
    _pendingFiles[path] = operation;
    _enqueue(operation);
    unawaited(operation.future.then<void>((_) {}, onError: (_, _) {}));
  }

  Future<void> retryPending({bool automatic = false,DateTime? now}) async {
    if (_closed) return;
    await _loadOutbox();
    final currentTime=(now??DateTime.now()).toUtc();
    for (final entry in [..._outbox.values]) {
      if (_closed) return;
      if (entry.state != SyncQueueState.error ||
          automatic && !entry.automaticRetryDue(currentTime)) {
        continue;
      }
      await retry(entry.path);
    }
  }

  Future<void> resolve(
    SyncConflict conflict,
    ConflictResolution resolution, {
    Uint8List? merged,
  }) {
    if (_closed) return Future.error(_closedError());
    if (resolution == ConflictResolution.deferred) return Future.value();
    final operation = _QueuedOperation<void>(
      () => _resolve(conflict, resolution, merged: merged),
    );
    _enqueue(operation);
    return operation.future;
  }

  Future<void> close() {
    _closed = true;
    return _closeFuture ??= _finishClose();
  }

  Future<void> _finishClose() async {
    try {
      if (_draining || _operations.isNotEmpty) {
        await (_idleCompleter ??= Completer<void>()).future;
      }
      await _outboxWrite;
      await _historyTail;
    } finally {
      onQueueChanged = null;
      if (_ownsRemote) _remote.close();
    }
  }

  StateError _closedError() => StateError('SyncEngine is closed');

  void _enqueue(_QueueEntry operation) {
    _operations.add(operation);
    unawaited(_drain());
  }

  Future<void> _drain() async {
    if (_draining) return;
    _draining = true;
    try {
      while (_operations.isNotEmpty) {
        final operation = _operations.removeFirst();
        if (operation case final _FileQueueEntry file) {
          if (identical(_pendingFiles[file.path], file)) {
            _pendingFiles.remove(file.path);
          }
          _activeFilePath = file.path;
        }
        try {
          await operation.run();
        } finally {
          _activeFilePath = null;
        }
      }
    } finally {
      _draining = false;
      if (_operations.isNotEmpty) {
        unawaited(_drain());
      } else {
        _idleCompleter?.complete();
        _idleCompleter = null;
      }
    }
  }

  Future<SyncResult> _runTrackedFile(String path) async {
    await _loadOutbox();
    if (_outbox[path] != null && _outbox[path]!.kind != SyncOperationKind.upload) {
      return const SyncResult(downloaded: 0, uploaded: 0, conflicts: []);
    }
    final current =
        _outbox[path] ??
        SyncQueueEntry(
          path: path,
          state: SyncQueueState.waiting,
          updatedAt: DateTime.now().toUtc(),
        );
    _outbox[path] = current.copyWith(
      state: SyncQueueState.sending,
      attempts: current.attempts + 1,
      clearError: true,
      updatedAt: DateTime.now().toUtc(),
    );
    await _saveOutbox();
    try {
      final result = await _synchronizeFile(path);
      if (!_pendingFiles.containsKey(path)) {
        if (result.conflicts.isEmpty) {
          _outbox.remove(path);
        } else {
          _outbox[path] = _outbox[path]!.copyWith(
            state: SyncQueueState.error,
            error: 'Обнаружен конфликт',
            retryable: false,
            updatedAt: DateTime.now().toUtc(),
          );
        }
      }
      await _saveOutbox();
      return result;
    } catch (error) {
      if (!_pendingFiles.containsKey(path)) {
        _outbox[path] = _outbox[path]!.copyWith(
          state: SyncQueueState.error,
          error: error.toString(),
          retryable: _isRetryable(error),
          updatedAt: DateTime.now().toUtc(),
        );
      }
      await _saveOutbox();
      rethrow;
    }
  }

  Future<SyncResult> _runTrackedMove(String from, String to) async {
    await _loadOutbox();
    final current = _outbox[from];
    if (current == null || current.kind != SyncOperationKind.move || current.destinationPath != to) {
      return const SyncResult(downloaded: 0, uploaded: 0, conflicts: []);
    }
    _outbox[from] = current.copyWith(
      state: SyncQueueState.sending,
      attempts: current.attempts + 1,
      clearError: true,
      updatedAt: DateTime.now().toUtc(),
    );
    await _saveOutbox();
    try {
      final document = await _local.read(to);
      if (document == null) {
        throw StateError('Перемещённый файл не найден: $to');
      }
      final state = await _loadState();
      final old = state[from];
      final remoteEntry = await _remote.entry(from);
      final destination = await _remote.entry(to);
      final localHash = await _hash(document.bytes);
      if (destination != null &&
          await _hash(await _remote.download(to)) != localHash) {
        throw WebDavPreconditionFailed(to);
      }
      WebDavEntry verified;
      if (remoteEntry == null) {
        // A completed move may have been interrupted before saving its state.
        if (destination == null && old != null) {
          throw WebDavPreconditionFailed(from);
        }
        verified =
            destination ?? await _checkedUpload(document, expectedHash: null);
      } else {
        final remoteHash = await _hash(await _remote.download(from));
        if (old == null ||
            remoteHash != old.hash ||
            remoteHash != localHash ||
            destination != null) {
          throw WebDavPreconditionFailed(from);
        }
        final parts = to.split('/');
        for (var index = 1; index < parts.length; index++) {
          await _remote.createDirectory(parts.take(index).join('/'));
        }
        // Some providers ignore conditional MOVE. Directory preparation may
        // take multiple round trips: recheck both resources afterwards.
        final latestSource=await _remote.entry(from);
        if(latestSource==null||await _hash(await _remote.download(from))!=localHash||
            await _remote.entry(to)!=null){
          throw WebDavPreconditionFailed(from);
        }
        await _remote.move(from,to,expectedEtag:latestSource.etag);
        final actual = await _remote.entry(to);
        if (actual == null ||
            await _hash(await _remote.download(to)) != localHash ||
            await _remote.entry(from) != null) {
          throw WebDavPreconditionFailed(from);
        }
        verified = actual;
      }
      state.remove(from);
      await _store.remove(_baseKey(from));
      await _record(to, document.bytes, verified.etag, state, entry: verified);
      await _saveState(state);
      if (!_pendingFiles.containsKey(from)) _outbox.remove(from);
      await _saveOutbox();
      return const SyncResult(downloaded: 0, uploaded: 1, conflicts: []);
    } catch (error) {
      if (!_pendingFiles.containsKey(from) && _outbox[from] != null) {
        _outbox[from] = _outbox[from]!.copyWith(
          state: SyncQueueState.error,
          error: error.toString(),
          retryable: _isRetryable(error),
          updatedAt: DateTime.now().toUtc(),
        );
      }
      await _saveOutbox();
      rethrow;
    }
  }

  Future<SyncResult> _runTrackedDelete(String path) async {
    await _loadOutbox();
    final current = _outbox[path];
    if (current == null || current.kind != SyncOperationKind.delete) {
      return const SyncResult(downloaded: 0, uploaded: 0, conflicts: []);
    }
    _outbox[path] = current.copyWith(
      state: SyncQueueState.sending,
      attempts: current.attempts + 1,
      clearError: true,
      updatedAt: DateTime.now().toUtc(),
    );
    await _saveOutbox();
    try {
      final state = await _loadState();
      final old = state[path];
      final remoteEntry = await _remote.entry(path);
      if (remoteEntry != null) {
        if (old == null ||
            await _hash(await _remote.download(path)) != old.hash) {
          throw WebDavPreconditionFailed(path);
        }
        await _remote.delete(path, expectedEtag: remoteEntry.etag);
        if (await _remote.entry(path) != null) {
          throw WebDavPreconditionFailed(path);
        }
      }
      state.remove(path);
      await _store.remove(_baseKey(path));
      await _saveState(state);
      if (!_pendingFiles.containsKey(path)) _outbox.remove(path);
      await _saveOutbox();
      return const SyncResult(downloaded: 0, uploaded: 1, conflicts: []);
    } catch (error) {
      if (!_pendingFiles.containsKey(path) && _outbox[path] != null) {
        _outbox[path] = _outbox[path]!.copyWith(
          state: SyncQueueState.error,
          error: error.toString(),
          retryable: _isRetryable(error),
          updatedAt: DateTime.now().toUtc(),
        );
      }
      await _saveOutbox();
      rethrow;
    }
  }

  bool _isRetryable(Object error) {
    if (error is! DioException) return false;
    final status = error.response?.statusCode;
    return status == null || status == 408 || status == 429 || status >= 500;
  }

  Future<void> _loadOutbox() {
    final existing = _outboxLoad;
    if (existing != null) return existing;
    final loading = _readOutbox();
    _outboxLoad = loading;
    unawaited(loading.then<void>((_) {}, onError: (Object error, StackTrace stack) {
      // A transient read failure must not permanently mark the queue loaded.
      if (identical(_outboxLoad, loading)) _outboxLoad = null;
    }));
    return loading;
  }

  Future<void> _readOutbox() async {
    try{
      _outboxQuarantineCount=(await _store.keys()).where((key)=>key.startsWith(syncOutboxQuarantinePrefix)).length;
    }catch(_){ /* metadata count is best-effort, never hides the active queue */ }
    final bytes=await _store.read(_outboxKey);
    if(bytes==null){_emitQueue();return;}
    var malformed=false;
    try{
      final values=jsonDecode(utf8.decode(bytes)) as List<Object?>;
      for(final value in values){
        try{
          final item=SyncQueueEntry.fromJson(Map<String,Object?>.from(value! as Map));
          final destination=item.destinationPath;
          if(!AttachmentPolicy.safePath(item.path)||isInternalVaultStoreKey(item.path)||
              item.attempts<0||
              item.kind==SyncOperationKind.move&&(destination==null||!AttachmentPolicy.safePath(destination)||isInternalVaultStoreKey(destination))){
            malformed=true;continue;
          }
          // A new in-memory request supersedes only its own historical path.
          _outbox.putIfAbsent(item.path,()=>item.state==SyncQueueState.sending
            ?item.copyWith(state:SyncQueueState.waiting):item);
        }catch(error){
          malformed=true;
          AppLog.warning('Sync','Повреждённая запись очереди: ${error.runtimeType}');
        }
      }
    }catch(error){
      malformed=true;
      AppLog.warning('Sync','Повреждена очередь: ${error.runtimeType}');
    }
    if(malformed){
      // Never replace an unreadable queue until its exact original bytes are
      // protected in the same encrypted profile store. Deduplicate by content.
      final key='$syncOutboxQuarantinePrefix${await _hash(bytes)}';
      final existing=await _store.read(key);
      if(existing==null){
        await _store.write(key,bytes);
        _outboxQuarantineCount++;
      }else if(_outboxQuarantineCount==0){
        _outboxQuarantineCount=1;
      }
      AppLog.warning('Sync','Сохранена зашифрованная резервная копия повреждённой очереди');
    }
    _emitQueue();
  }

  void _persistQueueInBackground() {
    unawaited(_saveOutbox().then<void>((_) {}, onError: (Object error, StackTrace stack) {
      AppLog.error('Sync', 'Не удалось сохранить очередь', error, stack);
    }));
  }

  Future<void> _saveOutbox() async {
    // Never persist a partial in-memory queue over unread durable operations.
    await _loadOutbox();
    final payload = Uint8List.fromList(
      utf8.encode(jsonEncode(_orderedOutbox().map((e) => e.toJson()).toList())),
    );
    final write = _outboxWrite.then((_) => _store.write(_outboxKey, payload));
    _outboxWrite = write.then<void>((_) {}, onError: (_, _) {});
    await write;
    _emitQueue();
  }

  List<SyncQueueEntry> _orderedOutbox() {
    final values = [..._outbox.values]
      ..sort((a, b) => a.updatedAt.compareTo(b.updatedAt));
    return List.unmodifiable(values);
  }

  void _emitQueue() => onQueueChanged?.call(_orderedOutbox());

  Future<SyncResult> _synchronize(SyncStopSignal? stop) async {
    if(stop?.requested==true)return const SyncResult(downloaded:0,uploaded:0,conflicts:[],cancelled:true);
    final batch = _local is BatchableVaultRepository
        ? _local as BatchableVaultRepository
        : null;
    await batch?.beginBatch();
    final stopwatch = Stopwatch()..start();
    AppLog.info('Sync', 'Синхронизация начата');
    try {
      final state = await _loadState()
        ..removeWhere((path, _) => _ignored(path));
      await _loadOutbox();
      final localRepo = _local;
      // Preserve snapshot semantics for repositories which only implement list.
      final snapshots = localRepo is MetadataVaultRepository
          ? <String, VaultDocument>{}
          : {for (final file in await localRepo.list()) file.path: file};
      final metadata = localRepo is MetadataVaultRepository
          ? await (localRepo as MetadataVaultRepository).listMetadata()
          : [
              for (final file in snapshots.values)
                VaultFileMetadata(
                  path: file.path,
                  contentHash: file.contentHash ?? await _hash(file.bytes),
                  size: file.bytes.length,
                ),
            ];
      final local = {
        for (final file in metadata)
          if (!_ignored(file.path) && !file.remoteOnly) file.path: file,
      };
      final remoteOnly = {
        for (final file in metadata)
          if (!_ignored(file.path) && file.remoteOnly) file.path: file,
      };
      final catalogue = localRepo is RemoteCatalogueVaultRepository
          ? localRepo as RemoteCatalogueVaultRepository
          : null;
      final policy = catalogue == null
          ? const AttachmentPolicy()
          : await readAttachmentPolicy();

      _progress('Получение списка файлов с WebDAV');
      final List<WebDavEntry> tree;
      try {
        tree=await _remote.listTree(stopRequested:()=>stop?.requested==true);
      } on WebDavListingCancelled {
        if(stop?.requested!=true)rethrow;
        await _saveState(state);
        return const SyncResult(downloaded:0,uploaded:0,conflicts:[],cancelled:true);
      }
      final remote = {
        for (final file in tree)
          if (!file.isDirectory && !_ignored(file.path)) file.path: file,
      };
      if(stop?.requested==true){
        await _saveState(state);
        return const SyncResult(downloaded:0,uploaded:0,conflicts:[],cancelled:true);
      }
      await _preflight(local, remote, state, policy: policy);
      final paths = {
        ...state.keys,
        ...local.keys,
        ...remoteOnly.keys,
        ...remote.keys,
      }.toList()..sort();
      // Explicit queued operations have their own conflict/retry lifecycle.
      final pendingPaths = {
        for (final operation in _outbox.values)
          if (operation.kind != SyncOperationKind.upload) operation.path,
        for (final operation in _outbox.values)
          if (operation.destinationPath != null) operation.destinationPath!,
      };
      final conflicts = <SyncConflict>[];
      var downloaded = 0;
      var deferred = 0;
      var uploaded = 0;
      var processed = 0;
      var checkpoint = 0;
      var cancelled = false;
      // Only prefetch small, previously unknown Markdown/Obsidian data files.
      // Continue applying, hashing and persisting each item in path order;
      // uploads, deletes, existing revisions and large/unknown sizes are not
      // parallelized. Future.wait drains every in-flight GET on failure.
      const windowSize = 4;
      const smallLimit = 128 * 1024;
      var pathIndex = 0;
      var prefetched = <String, Uint8List>{};

      for (final path in paths) {
        if(stop?.requested==true){cancelled=true;break;}
        if (pathIndex % windowSize == 0) {
          final candidates = paths.skip(pathIndex).take(windowSize).where((candidate) {
            final entry = remote[candidate];
            final lower = candidate.toLowerCase();
            return entry != null && entry.sizeKnown &&
                entry.size >= 0 && entry.size <= smallLimit &&
                (lower.endsWith('.md') || lower.endsWith('.base')) &&
                !pendingPaths.contains(candidate) && !_outbox.containsKey(candidate) &&
                !state.containsKey(candidate) && !local.containsKey(candidate) &&
                policy.shouldDownload(candidate);
          }).toList(growable:false);
          final payloads = await Future.wait(candidates.map(_remote.download));
          prefetched = {
            for (var index=0;index<candidates.length;index++) candidates[index]:payloads[index],
          };
        }
        if(stop?.requested==true){cancelled=true;break;}
        pathIndex++;
        if (checkpoint >= 32) {
          await _saveState(state);
          checkpoint = 0;
        }
        _progress(
          'Проверка $path',
          completed: processed++,
          total: paths.length,
        );
        if (pendingPaths.contains(path)) continue;
        final old = state[path];
        final localFile = local[path];
        final remoteFile = remote[path];

        if (catalogue != null && localFile == null) {
          if (remoteFile == null && remoteOnly.containsKey(path)) {
            await catalogue.forgetRemoteOnly(path);
            continue;
          }
          // Only new attachments may be deferred. A disappeared local payload
          // with a known baseline is restored as usual, regardless of policy.
          if (remoteFile != null &&
              old == null &&
              !_outbox.containsKey(path) &&
              !policy.shouldDownload(path)) {
            final deferredHere = await catalogue.rememberRemoteOnly(
              VaultFileMetadata(
                path: path,
                contentHash: null,
                size: remoteFile.sizeKnown ? remoteFile.size : null,
                modifiedAt: remoteFile.modifiedAt,
                etag: remoteFile.etag,
                remoteOnly: true,
              ),
            );
            if (deferredHere) {
              deferred++;
              checkpoint++;
              continue;
            }
          }
        }

        if (old != null &&
            localFile?.contentHash == old.hash &&
            remoteFile != null &&
            old.matches(remoteFile)) {
          // No decryption, content request or baseline write.
          continue;
        }

        final document =
            snapshots[path] ??
            (localFile == null && catalogue == null
                ? null
                : await _local.read(path));
        final localHash = document == null ? null : await _hash(document.bytes);

        if (remoteFile == null) {
          if (document == null) {
            // Keep the baseline: two missing copies are not proof of intent.
            continue;
          }
          if (old != null) {
            conflicts.add(
              SyncConflict(
                path: path,
                local: document.bytes,
                remote: Uint8List(0),
                remoteMissing: true,
                base: await _baseline(path, old),
              ),
            );
            continue;
          }
          try {
            final entry = await _checkedUpload(document, expectedHash: null);
            await _record(
              path,
              document.bytes,
              entry.etag,
              state,
              entry: entry,
            );
            uploaded++;
            checkpoint++;
          } on WebDavPreconditionFailed {
            conflicts.add(await _conflict(path, document.bytes));
          }
          continue;
        }

        // Even when metadata appears unchanged, verify the current bytes
        // before any remote write. Mail.ru ignores conditional requests.
        final bytes = prefetched.remove(path) ?? await _remote.download(path);
        final remoteHash = await _hash(bytes);
        if (document == null ||
            (old != null && localHash == old.hash && remoteHash != localHash)) {
          // A missing/unreadable cache is repaired, never propagated as delete.
          // Recheck local state after GET to avoid overwriting a concurrent edit.
          if (_outbox[path]?.kind == SyncOperationKind.delete ||
              _outbox[path]?.kind == SyncOperationKind.move) {
            continue;
          }
          final latest = await _local.read(path);
          final latestHash = latest == null ? null : await _hash(latest.bytes);
          if (latestHash != localHash) {
            if (latest != null) {
              conflicts.add(
                SyncConflict(
                  path: path,
                  local: latest.bytes,
                  remote: bytes,
                  base: await _baseline(path, old),
                ),
              );
            }
            continue;
          }
          if (catalogue != null && document == null) {
            final accepted = await catalogue.hydrateIfMissing(
              VaultDocument(
                path: path,
                bytes: bytes,
                modifiedAt: remoteFile.modifiedAt,
                etag: remoteFile.etag,
              ),
            );
            if (!accepted) {
              final latest = await _local.read(path);
              if (latest != null) {
                conflicts.add(
                  SyncConflict(
                    path: path,
                    local: latest.bytes,
                    remote: bytes,
                    base: await _baseline(path, old),
                  ),
                );
              }
              continue;
            }
            await _record(
              path,
              bytes,
              remoteFile.etag,
              state,
              entry: remoteFile,
            );
          } else {
            final accepted = await _acceptRemote(
              path, bytes, remoteFile, state, expectedLocalHash: localHash,
            );
            if (!accepted) {
              final latest = await _local.read(path);
              if (latest != null) {
                conflicts.add(SyncConflict(
                  path: path,
                  local: latest.bytes,
                  remote: bytes,
                  base: await _baseline(path, old),
                ));
              }
              continue;
            }
          }
          downloaded++;
          checkpoint++;
        } else if (remoteHash == localHash) {
          await _record(path, bytes, remoteFile.etag, state, entry: remoteFile);
          checkpoint++;
        } else if (old != null && remoteHash == old.hash) {
          try {
            final entry = await _checkedUpload(
              document,
              expectedHash: old.hash,
            );
            await _record(
              path,
              document.bytes,
              entry.etag,
              state,
              entry: entry,
            );
            uploaded++;
            checkpoint++;
          } on WebDavPreconditionFailed {
            conflicts.add(await _conflict(path, document.bytes));
          }
        } else {
          conflicts.add(
            SyncConflict(
              path: path,
              local: document.bytes,
              remote: bytes,
              base: await _baseline(path, old),
            ),
          );
        }
      }
      _progress(
        cancelled?'Сохранение выполненных операций':'Сохранение состояния синхронизации',
        completed: cancelled?processed:paths.length,
        total: paths.length,
      );
      await _saveState(state);
      stopwatch.stop();
      AppLog.info(
        'Sync',
        '${cancelled?'Синхронизация остановлена':'Синхронизация завершена'} за ${stopwatch.elapsedMilliseconds} мс: скачано $downloaded, отложено $deferred, отправлено $uploaded, конфликтов ${conflicts.length}',
      );
      return SyncResult(
        downloaded: downloaded,
        deferredAttachments: deferred,
        uploaded: uploaded,
        conflicts: conflicts,
        cancelled: cancelled,
      );
    } catch (error, stackTrace) {
      stopwatch.stop();
      AppLog.error(
        'Sync',
        'Синхронизация прервана через ${stopwatch.elapsedMilliseconds} мс',
        error,
        stackTrace,
      );
      rethrow;
    } finally {
      await batch?.endBatch();
    }
  }

  Future<void> _preflight(
    Map<String, VaultFileMetadata> local,
    Map<String, WebDavEntry> remote,
    Map<String, _SyncRecord> state, {
    required AttachmentPolicy policy,
  }) async {
    var downloadBytes = 0;
    for (final entry in remote.entries) {
      final known = state[entry.key];
      if (known == null &&
          local[entry.key] == null &&
          !_outbox.containsKey(entry.key) &&
          !policy.shouldDownload(entry.key)) {
        continue;
      }
      if (local[entry.key] == null ||
          known == null ||
          !known.matches(entry.value)) {
        downloadBytes += entry.value.size > 0 ? entry.value.size : 0;
      }
    }
    final reserve = downloadBytes ~/ 10 > 64 * 1024 * 1024
        ? downloadBytes ~/ 10
        : 64 * 1024 * 1024;
    final requiredLocal = downloadBytes + reserve;
    final availableLocal = await _capacity.availableBytes(_store.rootPath);
    if (downloadBytes > 0 &&
        availableLocal != null &&
        availableLocal < requiredLocal) {
      throw InsufficientSpaceException(
        requiredBytes: requiredLocal,
        availableBytes: availableLocal,
        location: 'устройство',
      );
    }

    var uploadBytes = 0;
    for (final entry in local.entries) {
      final known = state[entry.key];
      if (known == null || known.hash != entry.value.contentHash) {
        uploadBytes += entry.value.size ?? 0;
      }
    }
    if (uploadBytes == 0) return;
    try {
      final quota = await _remote.quota();
      if (quota.availableBytes case final available?
          when available < uploadBytes) {
        throw InsufficientSpaceException(
          requiredBytes: uploadBytes,
          availableBytes: available,
          location: 'WebDAV',
        );
      }
      if (quota.availableBytes == null) {
        AppLog.warning('Sync', 'WebDAV не сообщает доступную квоту');
      }
    } on InsufficientSpaceException {
      rethrow;
    } catch (error) {
      AppLog.warning('Sync', 'Не удалось получить квоту WebDAV: $error');
    }
  }

  Future<SyncResult> _synchronizeFile(String path) async {
    final stopwatch = Stopwatch()..start();
    AppLog.info('Sync', 'Точечная синхронизация начата: $path');
    try {
      final localFile = await _local.read(path);
      if (localFile == null) {
        throw StateError('Локальный файл не найден: $path');
      }
      final state = await _loadState();
      final old = state[path];
      final localHash = localFile.contentHash ?? await _hash(localFile.bytes);
      if (old != null && old.hash == localHash) {
        AppLog.info('Sync', 'Файл не изменился, отправка не требуется: $path');
        return const SyncResult(downloaded: 0, uploaded: 0, conflicts: []);
      }

      _progress('Отправка $path', completed: 0, total: 1);
      try {
        final entry = await _checkedUpload(localFile, expectedHash: old?.hash);
        await _record(path, localFile.bytes, entry.etag, state, entry: entry);
        await _saveState(state);
        _progress('Файл отправлен', completed: 1, total: 1);
        stopwatch.stop();
        AppLog.info(
          'Sync',
          'Точечная синхронизация завершена за ${stopwatch.elapsedMilliseconds} мс: отправлен $path',
        );
        return const SyncResult(downloaded: 0, uploaded: 1, conflicts: []);
      } on WebDavPreconditionFailed {
        final conflict = await _conflict(path, localFile.bytes);
        AppLog.warning('Sync', 'Точечная отправка обнаружила конфликт: $path');
        return SyncResult(downloaded: 0, uploaded: 0, conflicts: [conflict]);
      }
    } catch (error, stackTrace) {
      stopwatch.stop();
      AppLog.error(
        'Sync',
        'Точечная синхронизация прервана через ${stopwatch.elapsedMilliseconds} мс: $path',
        error,
        stackTrace,
      );
      rethrow;
    }
  }

  Future<void> _resolve(
    SyncConflict conflict,
    ConflictResolution resolution, {
    Uint8List? merged,
  }) async {
    AppLog.info(
      'Sync',
      'Разрешение конфликта ${conflict.path}: ${resolution.name}',
    );
    final state = await _loadState();
    await _loadOutbox();
    final oldOutbox = _outbox[conflict.path];
    final existing = await _remote.entry(conflict.path);
    final currentRemote = existing == null
        ? null
        : await _remote.download(conflict.path);
    if ((currentRemote == null) != conflict.remoteMissing ||
        (currentRemote != null && await _hash(currentRemote) != await _hash(conflict.remote))) {
      throw WebDavPreconditionFailed(conflict.path);
    }
    final currentLocal = await _local.read(conflict.path);
    final localHash = currentLocal == null ? null : await _hash(currentLocal.bytes);
    if ((currentLocal == null) != conflict.localMissing ||
        (localHash != null && localHash != await _hash(conflict.local))) {
      throw StateError('Local revision changed for ${conflict.path}');
    }
    if (resolution == ConflictResolution.remote) {
      if (existing == null) {
        await _deleteResolvedLocal(conflict.path, localHash);
        state.remove(conflict.path);
        await _store.remove(_baseKey(conflict.path));
      } else {
        final document = VaultDocument(
          path: conflict.path,
          bytes: currentRemote!,
          modifiedAt: existing.modifiedAt,
          etag: existing.etag,
        );
        await _writeResolvedLocal(document, localHash);
        await _record(conflict.path, document.bytes, existing.etag, state, entry: existing);
      }
    } else {
      final bytes = resolution == ConflictResolution.merged
          ? merged
          : conflict.local;
      if (bytes == null) throw ArgumentError('Merged content is required');
      if (resolution == ConflictResolution.local && currentLocal == null) {
        if (existing != null) {
          await _remote.delete(conflict.path, expectedEtag: existing.etag);
          if (await _remote.entry(conflict.path) != null) {
            throw WebDavPreconditionFailed(conflict.path);
          }
        }
        await _deleteResolvedLocal(conflict.path, localHash);
        state.remove(conflict.path);
        await _store.remove(_baseKey(conflict.path));
      } else {
        final document = VaultDocument(
          path: conflict.path,
          bytes: bytes,
          modifiedAt: DateTime.now().toUtc(),
        );
        final entry = await _checkedUpload(
          document,
          expectedHash: currentRemote == null
              ? null
              : await _hash(currentRemote),
        );
        // The user may edit the note while HTTP upload is in flight. If
        // that happened, preserve the newer local bytes and old baseline;
        // the next sync can reconcile them with the now-verified remote.
        await _writeResolvedLocal(document, localHash);
        await _record(conflict.path, bytes, entry.etag, state, entry: entry);
      }
    }
    await _saveState(state);
    if (oldOutbox != null && oldOutbox.kind == SyncOperationKind.upload &&
        oldOutbox.state == SyncQueueState.error &&
        identical(_outbox[conflict.path], oldOutbox) &&
        !_pendingFiles.containsKey(conflict.path)) {
      _outbox.remove(conflict.path);
      await _saveOutbox();
    }
    AppLog.info('Sync', 'Конфликт разрешён: ${conflict.path}');
  }

  Future<void> _writeResolvedLocal(VaultDocument document, String? expectedHash) async {
    if (!await _replaceLocalIfUnchanged(document, expectedHash)) {
      throw StateError('Local revision changed for ${document.path}');
    }
  }

  Future<bool> _replaceLocalIfUnchanged(VaultDocument document, String? expectedHash) async {
    final local = _local;
    if (local is ConditionalVaultRepository) {
      return (local as ConditionalVaultRepository).replaceIfUnchanged(document, expectedHash);
    }
    final current = await local.read(document.path);
    final hash = current == null ? null : await _hash(current.bytes);
    if (hash != expectedHash) return false;
    await local.write(document);
    return true;
  }

  Future<void> _deleteResolvedLocal(String path, String? expectedHash) async {
    final local = _local;
    if (local is ConditionalVaultRepository) {
      if (!await (local as ConditionalVaultRepository).deleteIfUnchanged(path, expectedHash)) {
        throw StateError('Local revision changed for $path');
      }
      return;
    }
    final current = await local.read(path);
    final hash = current == null ? null : await _hash(current.bytes);
    if (hash != expectedHash) throw StateError('Local revision changed for $path');
    await local.delete(path);
  }

  Future<bool> _acceptRemote(
    String path,
    Uint8List bytes,
    WebDavEntry entry,
    Map<String, _SyncRecord> state, {
    required String? expectedLocalHash,
  }) async {
    final accepted = await _replaceLocalIfUnchanged(
      VaultDocument(
        path: path,
        bytes: bytes,
        modifiedAt: entry.modifiedAt,
        etag: entry.etag,
      ),
      expectedLocalHash,
    );
    if (!accepted) return false;
    await _record(path, bytes, entry.etag, state, entry: entry);
    return true;
  }

  Future<Uint8List?> _baseline(String path, _SyncRecord? record) async {
    if (record == null) return null;
    final bytes = await _store.read(_baseKey(path));
    if (bytes == null || await _hash(bytes) != record.hash) return null;
    return bytes;
  }

  Future<SyncConflict> _conflict(String path, Uint8List local) async {
    final entry = await _remote.entry(path);
    final state = await _loadState();
    return SyncConflict(
      path: path,
      local: local,
      remote: entry == null ? Uint8List(0) : await _remote.download(path),
      remoteMissing: entry == null,
      base: await _baseline(path, state[path]),
    );
  }

  /// Refuse overwrite unless the remote still matches our baseline. Verify
  /// readback because some WebDAV providers ignore If-Match/If-None-Match.
  Future<WebDavEntry> _checkedUpload(
    VaultDocument document, {
    required String? expectedHash,
  }) async {
    final path = document.path;
    final targetHash = await _hash(document.bytes);
    final existing = await _remote.entry(path);
    if (existing != null) {
      final currentHash = await _hash(await _remote.download(path));
      // Retrying an interrupted upload is safe if the exact bytes exist.
      if (currentHash == targetHash) return existing;
      if (expectedHash == null || currentHash != expectedHash) {
        throw WebDavPreconditionFailed(path);
      }
    } else if (expectedHash != null) {
      throw WebDavPreconditionFailed(path);
    }
    // An existing object already has its parent folders. Avoid redundant
    // MKCOL requests and their race window on ordinary edits.
    if(existing==null){
      final parts=path.split('/');
      for(var index=1;index<parts.length;index++){
        await _remote.createDirectory(parts.take(index).join('/'));
      }
      if(parts.length>1){
        // A second device might create the new path while MKCOL is in flight.
        // Do not rely solely on If-None-Match: some servers ignore it.
        final appeared=await _remote.entry(path);
        if(appeared!=null){
          if(await _hash(await _remote.download(path))==targetHash)return appeared;
          throw WebDavPreconditionFailed(path);
        }
      }
    }
    await _remote.upload(path,document.bytes,expectedEtag:existing?.etag);
    final verified = await _remote.entry(path);
    if (verified == null ||
        await _hash(await _remote.download(path)) != targetHash) {
      throw WebDavPreconditionFailed(path);
    }
    return verified;
  }

  Future<void> _record(
    String path,
    Uint8List bytes,
    String? etag,
    Map<String, _SyncRecord> state, {
    WebDavEntry? entry,
  }) async {
    state[path] = _SyncRecord(
      hash: await _hash(bytes),
      etag: etag,
      size: entry?.sizeKnown == true ? entry!.size : null,
      modifiedAt: entry?.modifiedAt,
    );
    await _store.write(_baseKey(path), bytes);
  }

  Future<String> _hash(Uint8List bytes) async =>
      base64UrlEncode((await _sha256.hash(bytes)).bytes);
  String _baseKey(String path) => '__base__:$path';

  bool _ignored(String path) =>
      isInternalVaultStoreKey(path) ||
      path == '.obsidian' ||
      path.startsWith('.obsidian/') ||
      path.contains('/.obsidian/') ||
      path.startsWith('.git/') ||
      path.startsWith('.trash/') ||
      path.endsWith('.tmp') ||
      path.contains('/.DS_Store');

  void _progress(String message, {int? completed, int? total}) =>
      _onProgress?.call(
        SyncProgress(message: message, completed: completed, total: total),
      );

  Future<Map<String, _SyncRecord>> _loadState() async {
    final bytes = await _store.read(_stateKey);
    if (bytes == null) return {};
    final json = jsonDecode(utf8.decode(bytes)) as Map<String, Object?>;
    return {
      for (final entry in json.entries)
        entry.key: _SyncRecord.fromJson(entry.value! as Map<String, Object?>),
    };
  }

  Future<void> _saveState(Map<String, _SyncRecord> state) => _store.write(
    _stateKey,
    Uint8List.fromList(
      utf8.encode(
        jsonEncode({
          for (final entry in state.entries) entry.key: entry.value.toJson(),
        }),
      ),
    ),
  );
}

abstract interface class _QueueEntry {
  Future<void> run();
}

class _QueuedOperation<T> implements _QueueEntry {
  _QueuedOperation(this._action);

  final Future<T> Function() _action;
  final Completer<T> _completer = Completer<T>();

  Future<T> get future => _completer.future;

  @override
  Future<void> run() async {
    try {
      _completer.complete(await _action());
    } catch (error, stackTrace) {
      _completer.completeError(error, stackTrace);
    }
  }
}

final class _FileQueueEntry extends _QueuedOperation<SyncResult> {
  _FileQueueEntry(this.path, Future<SyncResult> Function() action, {
    this.kind = SyncOperationKind.upload, this.destinationPath,
  }) : super(action);

  final String path;
  final SyncOperationKind kind;
  final String? destinationPath;
  bool superseded = false;

  @override
  Future<void> run() async {
    if (superseded) {
      _completer.complete(const SyncResult(downloaded: 0, uploaded: 0, conflicts: []));
      return;
    }
    await super.run();
  }
}

class _SyncRecord {
  const _SyncRecord({
    required this.hash,
    required this.etag,
    this.size,
    this.modifiedAt,
  });
  final String hash;
  final String? etag;
  final int? size;
  final DateTime? modifiedAt;

  bool matches(WebDavEntry entry) {
    if (etag != null && entry.etag != null) return etag == entry.etag;
    if (etag != null || entry.etag != null) return false;
    return entry.sizeKnown &&
        size != null &&
        size! >= 0 &&
        size == entry.size &&
        modifiedAt != null &&
        modifiedAt!.millisecondsSinceEpoch != 0 &&
        modifiedAt!.isAtSameMomentAs(entry.modifiedAt);
  }

  factory _SyncRecord.fromJson(Map<String, Object?> json) => _SyncRecord(
    hash: json['hash']! as String,
    etag: json['etag'] as String?,
    size: json['size'] as int?,
    modifiedAt: DateTime.tryParse(json['modifiedAt']?.toString() ?? ''),
  );
  Map<String, Object?> toJson() => {
    'hash': hash,
    'etag': etag,
    'size': size,
    'modifiedAt': modifiedAt?.toUtc().toIso8601String(),
  };
}
