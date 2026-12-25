import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../core/sync/sync_engine.dart';
import '../core/crypto/encrypted_object_store.dart';
import '../core/sync/attachment_policy.dart';
import '../core/vault/vault_models.dart';
import '../core/sync/sync_models.dart';
import '../core/sync/sync_run_summary.dart';
import '../core/sync/webdav_client.dart';
import '../core/sync/webdav_profile.dart';
import '../core/vault/report_layout.dart';
import '../shared/app_log.dart';
import 'vault_controller.dart';

typedef SyncEngineFactory =
    SyncEngine Function(
      WebDavProfile profile,
      ValueChanged<SyncProgress> onProgress,
    );

class SyncController extends ChangeNotifier {
  SyncController(VaultController vault, {SyncEngineFactory? engineFactory})
    : _vault = vault,
      _engineFactory =
          engineFactory ??
          ((profile, onProgress) => SyncEngine(
            local: vault.cache,
            store: vault.store,
            remote: WebDavClient(profile.credentials),
            onProgress: onProgress,
          ));

  final VaultController _vault;
  final SyncEngineFactory _engineFactory;
  SyncEngine? _engine;
  EncryptedObjectStore? _engineStore;
  bool _disposed = false;
  bool _closingWorkspace = false;
  Timer? _noticeTimer;
  Timer? _retryTimer;

  int _pendingOperations = 0;
  bool get busy => _pendingOperations > 0;
  final _fullSyncStops=<SyncStopSignal>[];
  bool get fullSyncActive=>_fullSyncStops.isNotEmpty;
  bool _lastFullSyncCancelled=false;
  bool get lastFullSyncCancelled=>_lastFullSyncCancelled;
  bool get fullSyncStopping=>_fullSyncStops.any((signal)=>signal.requested);
  void stopFullSync(){
    for(final signal in _fullSyncStops){signal.request();}
    notifyListeners();
  }
  String? error;
  String? syncMessage;
  List<SyncRunSummary> recentSyncRuns=const [];
  int _runHistorySequence=0;
  List<SyncConflict> conflicts = const [];
  List<SyncQueueEntry> queue = const [];
  int outboxQuarantineCount=0;
  SyncProgress? progress;
  int attachmentPolicyRevision = 0;
  AttachmentPolicy? currentAttachmentPolicy;
  int _attachmentPolicyReadSequence = 0;
  String? operationNotice;
  bool operationNoticeIsError = false;
  bool operationNoticeInProgress = false;
  WebDavProfile? activeProfile;
  Future<void> Function()? onVaultChanged;
  Future<void> Function(DateTime value)? onSynchronized;

  void configure(WebDavProfile? profile) {
    if (_disposed) throw StateError('SyncController is disposed');
    if (_engine != null) {
      throw StateError('Закройте текущий SyncEngine перед перенастройкой');
    }
    activeProfile = profile;
    _runHistorySequence++;
    recentSyncRuns=const [];
    outboxQuarantineCount=0;
    _closingWorkspace = false;
    currentAttachmentPolicy = null;
    attachmentPolicyRevision++;
    if (profile == null || !_vault.ready) {
      _engine = null;
      _engineStore = null;
      if (profile == null) {
        queue = const [];
        conflicts = const [];
        progress = null;
        error = null;
        _noticeTimer?.cancel();
        operationNotice = null;
        operationNoticeIsError = false;
        operationNoticeInProgress = false;
      }
    } else {
      late final SyncEngine engine;
      engine = _engineFactory(profile, (value) {
        if (_disposed || !identical(_engine, engine)) return;
        progress = value;
        notifyListeners();
      });
      engine.onQueueChanged = (entries) {
        if (_disposed || !identical(_engine, engine)) return;
        queue = entries;
        outboxQuarantineCount=engine.outboxQuarantineCount;
        notifyListeners();
      };
      _engine = engine;
      _engineStore = _vault.store;
      // Initial policy is profile-local. Never let a delayed read from a
      // previous profile populate the active UI.
      unawaited(_refreshAttachmentPolicy(engine));
      unawaited(_refreshRunHistory(engine));
      unawaited(engine.restorePending().then<void>((_) {},onError:(Object _,StackTrace _){
        if(!_disposed&&identical(_engine,engine)){
          error='Не удалось восстановить очередь синхронизации. Исходные данные не заменены.';
          notifyListeners();
        }
      }));
      _retryTimer?.cancel();
      _retryTimer = Timer.periodic(const Duration(seconds: 30), (_) {
        unawaited(engine.retryPending(automatic: true));
      });
    }
    notifyListeners();
  }

  Future<void> _refreshRunHistory(SyncEngine engine)async{
    final sequence=++_runHistorySequence;
    try {
      final runs=await engine.readRunHistory();
      if(_disposed||!identical(_engine,engine)||sequence!=_runHistorySequence)return;
      recentSyncRuns=runs;notifyListeners();
    } catch(_) { /* local diagnostics must not block opening a workspace */ }
  }

  Future<void> clearRunHistory()async{
    final engine=_engine;
    if(engine==null||busy||fullSyncActive)throw StateError('Дождитесь окончания синхронизации');
    _beginOperation();
    final sequence=++_runHistorySequence;
    try {
      await engine.clearRunHistory();
      if(!_disposed&&identical(_engine,engine)&&sequence==_runHistorySequence){
        recentSyncRuns=const [];notifyListeners();
      }
    } finally { _endOperation(); }
  }

  Future<AttachmentPolicy> readAttachmentPolicy() =>
      _engine?.readAttachmentPolicy() ?? Future.value(const AttachmentPolicy());

  Future<void> _refreshAttachmentPolicy(SyncEngine engine) async {
    final sequence = ++_attachmentPolicyReadSequence;
    final policy = await engine.readAttachmentPolicy();
    if (!_attachmentWorkspaceCurrent(engine) ||
        sequence != _attachmentPolicyReadSequence) {
      return;
    }
    currentAttachmentPolicy = policy;
    attachmentPolicyRevision++;
    notifyListeners();
  }

  bool _attachmentWorkspaceCurrent(SyncEngine engine,{EncryptedObjectStore? expectedStore})=>
      !_disposed&&!_closingWorkspace&&identical(_engine,engine)&&_vault.ready&&
      identical(_engineStore,_vault.store)&&(expectedStore==null||identical(_vault.store,expectedStore));

  SyncEngine _attachmentEngine(EncryptedObjectStore? expectedStore){
    final engine=_engine;
    if(engine==null||!_attachmentWorkspaceCurrent(engine,expectedStore:expectedStore)){
      throw StateError('Хранилище было переключено или WebDAV не настроен');
    }
    return engine;
  }

  void _requireAttachmentWorkspace(SyncEngine engine,EncryptedObjectStore? expectedStore){
    if(!_attachmentWorkspaceCurrent(engine,expectedStore:expectedStore))throw StateError('Хранилище было переключено');
  }

  Future<void> setAttachmentPolicy(AttachmentPolicy policy) async {
    final engine = _attachmentEngine(null);
    _beginOperation();
    try {
      await engine.setAttachmentPolicy(policy);
      _requireAttachmentWorkspace(engine,null);
      await _refreshAttachmentPolicy(engine);
    } finally { _endOperation(); }
  }

  Future<void> setAttachmentsPinned(Iterable<String> paths,bool pinned,{required EncryptedObjectStore expectedStore})async{
    final engine=_attachmentEngine(expectedStore);
    _beginOperation();
    try {
      await engine.setAttachmentsPinned(paths,pinned);
      _requireAttachmentWorkspace(engine,expectedStore);
      await _refreshAttachmentPolicy(engine);
    } finally { _endOperation(); }
  }

  Future<void> setAttachmentPinned(String path,bool pinned,{EncryptedObjectStore? expectedStore})async{
    final engine=_attachmentEngine(expectedStore);
    _beginOperation();
    try {
      await engine.setAttachmentPinned(path,pinned);
      _requireAttachmentWorkspace(engine,expectedStore);
      await _refreshAttachmentPolicy(engine);
    } finally { _endOperation(); }
  }

  Future<VaultDocument> downloadAttachment(String path,{
    bool pin=false,EncryptedObjectStore? expectedStore,
  })async{
    final engine=_attachmentEngine(expectedStore);
    _beginOperation();
    try{
      final result=await engine.downloadAttachment(path,pin:pin);
      _requireAttachmentWorkspace(engine,expectedStore);
      await _vault.refreshIndex();
      _requireAttachmentWorkspace(engine,expectedStore);
      syncMessage='Вложение доступно офлайн: $path';
      return result;
    }finally{
      if(_attachmentWorkspaceCurrent(engine,expectedStore:expectedStore)){
        progress=null;
        if(pin)await _refreshAttachmentPolicy(engine);
      }
      _endOperation();
    }
  }

  Future<void> synchronize() async {
    final engine = _engine;
    if (engine == null) return;
    final stop=SyncStopSignal();
    _fullSyncStops.add(stop);
    _lastFullSyncCancelled=false;
    final started=DateTime.now().toUtc(),elapsed=Stopwatch()..start();
    SyncRunSummary? summary;
    try {
      await _run('Синхронизация', () async {
        try {
        final result=await engine.synchronize(stop:stop);
        if (_disposed || !identical(_engine, engine)) return;
        _lastFullSyncCancelled=result.cancelled;
        if(result.cancelled){
          final combined={for(final item in conflicts)item.path:item,
            for(final item in result.conflicts)item.path:item};
          conflicts=combined.values.toList(growable:false);
          syncMessage='Остановлено · Загружено: ${result.downloaded} · отправлено: ${result.uploaded}';
          await _vault.refreshIndex();
          // Do not mark a partial sync as completed or start derived reports.
          summary=SyncRunSummary(startedAt:started,elapsed:elapsed.elapsed,outcome:SyncRunOutcome.stopped,
            downloaded:result.downloaded,uploaded:result.uploaded,deferred:result.deferredAttachments,conflicts:result.conflicts.length);
          return;
        }
        final unresolved = <SyncConflict>[];
        for (final conflict in result.conflicts) {
          if (conflict.path != ReportLayoutConfig.path) {
            unresolved.add(conflict);
            continue;
          }
          try {
            final local = ReportLayoutConfig.decode(
              utf8.decode(conflict.local, allowMalformed: true),
            );
            final remote = ReportLayoutConfig.decode(
              utf8.decode(conflict.remote, allowMalformed: true),
            );
            await engine.resolve(
              conflict,
              ConflictResolution.merged,
              merged: _vault.parser.encode(
                ReportLayoutConfig.merge(local, remote).encode(),
              ),
            );
          } catch (mergeError, stackTrace) {
            AppLog.error(
              'Reports',
              'Не удалось объединить конфигурации',
              mergeError,
              stackTrace,
            );
            unresolved.add(conflict);
          }
        }
        if (_disposed || !identical(_engine, engine)) return;
        conflicts = unresolved;
        syncMessage =
            'Загружено: ${result.downloaded} · отправлено: ${result.uploaded}'
            '${result.deferredAttachments == 0 ? '' : ' · только в облаке: ${result.deferredAttachments}'}'
            '${unresolved.isEmpty ? '' : ' · конфликтов: ${unresolved.length}'}';
        await _vault.refreshIndex();
        await onVaultChanged?.call();
        final now = DateTime.now().toUtc();
        await onSynchronized?.call(now);
        summary=SyncRunSummary(startedAt:started,elapsed:elapsed.elapsed,outcome:SyncRunOutcome.completed,
          downloaded:result.downloaded,uploaded:result.uploaded,deferred:result.deferredAttachments,conflicts:unresolved.length);
        } catch(error) {
          summary=SyncRunSummary.failure(started,elapsed.elapsed,error);
          rethrow;
        }
      });
    } finally {
      final completed=summary;
      if(completed!=null&&!_disposed&&identical(_engine,engine)){
        final sequence=++_runHistorySequence;
        List<SyncRunSummary> runs;
        try { runs=await engine.recordRunSummary(completed); }
        catch(_) { runs=List.unmodifiable([completed,...recentSyncRuns].take(12)); }
        if(!_disposed&&identical(_engine,engine)&&sequence==_runHistorySequence){
          recentSyncRuns=runs;
        }
      }
      _fullSyncStops.remove(stop);
      if(_fullSyncStops.isEmpty)progress = null;
      notifyListeners();
    }
  }

  Future<void> resolveConflict(
    SyncConflict conflict,
    ConflictResolution resolution, {
    String? merged,
  }) async {
    final engine = _engine;
    if (engine == null) return;
    await _run('Разрешение конфликта ${conflict.path}', () async {
      await engine.resolve(
        conflict,
        resolution,
        merged: merged == null ? null : _vault.parser.encode(merged),
      );
      if (_disposed || !identical(_engine, engine)) return;
      conflicts = conflicts
          .where((item) => item.path != conflict.path)
          .toList(growable: false);
      await _vault.refreshIndex();
      await onVaultChanged?.call();
    });
  }

  Future<void> _lifeQueue = Future<void>.value();
  Future<void> _captureLife(String type, String path, {String oldPath = '', bool queueOnly = false}) {
    final sourceStore = _vault.store;
    final operation = _lifeQueue.then((_) async {
      try {
        if (!identical(sourceStore, _vault.store)) return;
        final recorded = await _vault.recordLifeFileEvent(
          type: type,
          path: path,
          oldPath: oldPath,
        );
        final engine = _engine;
        if (recorded != null && engine != null && identical(sourceStore, _vault.store)) {
          final delivery = _finishLifeFile(engine, sourceStore, recorded);
          if (queueOnly) {
            // The journal entry itself is already durable. The user must
            // not wait for its network upload before queueing the edited note.
            unawaited(delivery);
            await engine.persistPending();
          } else {
            await delivery;
          }
        }
      } catch (error) {
        AppLog.warning(
          'LifeLog',
          'Не удалось сохранить техническую запись: $error',
        );
      }
    });
    _lifeQueue = operation;
    return operation;
  }

  Future<void> _finishLifeFile(
    SyncEngine engine, EncryptedObjectStore sourceStore, String recorded,
  ) async {
    try {
      final result = await engine.synchronizeFile(recorded);
      if (!_disposed && identical(engine, _engine) && identical(sourceStore, _vault.store)) {
        conflicts = [
          ...conflicts.where((item) => item.path != recorded),
          ...result.conflicts,
        ];
        notifyListeners();
      }
    } catch (error) {
      AppLog.warning('LifeLog', 'Технический журнал остался локально: $error');
    }
  }

  Future<void> saveNote(String path, String source) async {
    await _saveNote(path, source);
  }

  Future<String> saveEditedNote(String path, String source, {
    required String expectedHash,
    required EncryptedObjectStore expectedStore,
  }) async => (await _saveNote(path, source, expectedHash: expectedHash, expectedStore: expectedStore))!;

  Future<String> saveNewNoteIfAbsent(String path, String source, {
    required EncryptedObjectStore expectedStore,
  }) async => (await _saveNote(path, source, expectedStore: expectedStore))!;

  /// Persist local bytes and the outgoing intent before returning. Network
  /// delivery continues separately, including when WebDAV is slow/offline.
  Future<String> saveEditedNoteQueued(String path, String source, {
    required String expectedHash,
    required EncryptedObjectStore expectedStore,
  }) async => (await _saveNote(path, source, expectedHash: expectedHash,
      expectedStore: expectedStore, queueOnly: true))!;

  Future<String> saveNewNoteQueued(String path, String source, {
    required EncryptedObjectStore expectedStore,
  }) async => (await _saveNote(path, source, expectedStore: expectedStore, queueOnly: true))!;

  Future<String?> _saveNote(String path, String source, {
    String? expectedHash,
    EncryptedObjectStore? expectedStore,
    bool queueOnly = false,
  }) async {
    _beginOperation();
    try {
      if (expectedStore != null && !identical(_vault.store, expectedStore)) {
        throw StateError('Хранилище было переключено');
      }
      final previous = await _vault.read(path);
      String? savedHash;
      if (expectedStore != null) {
        savedHash = await _vault.saveLocalIfUnchanged(path, source, expectedHash: expectedHash, expectedStore: expectedStore);
      } else {
        await _vault.saveLocal(path, source);
      }
      if (expectedStore != null && !identical(_vault.store, expectedStore)) {
        throw StateError('Хранилище было переключено');
      }
      if (previous != null && previous.text != source) {
        await _captureLife('edit', path, queueOnly: queueOnly);
      }
      // The vault index is already refreshed by the local write. Do not
      // await derived report/notification hooks that may perform network IO
      // for an explicitly local-first save. Refresh on ordinary sync later.
      if (!queueOnly) await onVaultChanged?.call();
      if (expectedStore != null && !identical(_vault.store, expectedStore)) {
        throw StateError('Хранилище было переключено');
      }
      final engine = _engine;
      if (engine == null) {
        if (activeProfile == null) {
          _showNotice('Сохранено локально');
        } else {
          _showNotice('Сохранено локально · WebDAV недоступен', isError: true);
        }
        return savedHash;
      }
      error = null;
      if (queueOnly) {
        final operation = engine.synchronizeFile(path);
        unawaited(_finishQueuedNote(engine, path, operation));
        try {
          await engine.persistPending();
          if (!_disposed && identical(_engine, engine) && engine.queue.any((entry) => entry.path == path)) {
            _showNotice('Сохранено локально · в очереди WebDAV');
          }
        } catch (exception, stackTrace) {
          // Local content is already durable. Never encourage a blind retry
          // of the event merely because persisting the remote queue failed.
          if (!_disposed && identical(_engine, engine)) {
            error = exception.toString();
            AppLog.error('Editor', 'Не удалось сохранить очередь; локальная заметка осталась', exception, stackTrace);
            _showNotice('Сохранено локально · проверьте синхронизацию', isError: true);
          }
        }
        return savedHash;
      }
      _showNotice('Отправка в WebDAV…', inProgress: true);
      try {
        final result = await engine.synchronizeFile(path);
        conflicts = [
          ...conflicts.where((item) => item.path != path),
          ...result.conflicts,
        ];
        if (result.conflicts.isNotEmpty) {
          _showNotice('Сохранено локально · обнаружен конфликт', isError: true);
        } else {
          syncMessage = result.uploaded == 0
              ? 'Файл уже актуален: $path'
              : 'Отправлен: $path';
          _showNotice(
            result.uploaded == 0
                ? 'Сохранено · серверная версия уже актуальна'
                : 'Сохранено и отправлено в WebDAV',
          );
        }
      } catch (exception, stackTrace) {
        error = exception.toString();
        AppLog.error(
          'Editor',
          'Файл сохранён локально, но не отправлен: $path',
          exception,
          stackTrace,
        );
        _showNotice('Сохранено локально · ошибка WebDAV', isError: true);
      } finally {
        progress = null;
      }
      return savedHash;
    } finally {
      _endOperation();
    }
  }

  Future<void> _finishQueuedNote(SyncEngine engine, String path, Future<SyncResult> operation) async {
    try {
      final result = await operation;
      if (_disposed || !identical(_engine, engine)) return;
      conflicts = [...conflicts.where((item)=>item.path != path), ...result.conflicts];
      if (result.conflicts.isNotEmpty) {
        _showNotice('Сохранено локально · обнаружен конфликт', isError: true);
      } else {
        _showNotice('Сохранено и отправлено в WebDAV');
      }
    } catch (exception, stackTrace) {
      if (_disposed || !identical(_engine, engine)) return;
      error = exception.toString();
      AppLog.error('Editor', 'Локальная заметка остаётся в очереди', exception, stackTrace);
      _showNotice('Сохранено локально · ошибка WebDAV', isError: true);
    }
  }

  Future<void> saveAttachmentIfAbsent(String path, Uint8List bytes, {
    required EncryptedObjectStore expectedStore,
  }) async {
    _beginOperation();
    try {
      await _vault.createAttachment(path, bytes, expectedStore: expectedStore);
      if (!identical(_vault.store, expectedStore)) throw StateError('Хранилище было переключено');
      await onVaultChanged?.call();
      if (!identical(_vault.store, expectedStore)) throw StateError('Хранилище было переключено');
      await _sendAttachment(path);
    } finally {
      _endOperation();
    }
  }

  Future<void> saveAttachment(String path, Uint8List bytes) async {
    _beginOperation();
    try {
      final store = _vault.store;
      await _vault.saveBytes(path, bytes);
      await onVaultChanged?.call();
      if (!identical(_vault.store, store)) throw StateError('Хранилище было переключено');
      await _sendAttachment(path);
    } finally {
      _endOperation();
    }
  }

  Future<void> _sendAttachment(String path) async {
    final engine = _engine;
    if (engine == null) {
      _showNotice('Вложение сохранено локально');
      return;
    }
    error = null;
    _showNotice('Отправка вложения…', inProgress: true);
    try {
      final result = await engine.synchronizeFile(path);
      if (_disposed || !identical(_engine, engine)) return;
      conflicts = [
        ...conflicts.where((item)=>item.path != path),
        ...result.conflicts,
      ];
      if (result.conflicts.isNotEmpty) {
        _showNotice('Вложение сохранено локально · обнаружен конфликт', isError: true);
      } else {
        _showNotice(result.uploaded == 0 ? 'Вложение уже актуально' : 'Вложение сохранено и отправлено');
      }
    } catch (exception, stackTrace) {
      if (_disposed || !identical(_engine, engine)) return;
      error = exception.toString();
      AppLog.error('Attachment', 'Вложение осталось в outbox: $path', exception, stackTrace);
      _showNotice('Вложение сохранено локально · ошибка WebDAV', isError: true);
    } finally {
      if (identical(_engine, engine)) progress = null;
    }
  }

  Future<void> moveEditedNote(String from, String to, {
    required String expectedHash,
    required EncryptedObjectStore expectedStore,
  }) => _moveNote(from, to, expectedHash: expectedHash, expectedStore: expectedStore);

  Future<void> moveNote(String from, String to) => _moveNote(from, to);

  Future<void> _moveNote(String from, String to, {
    String? expectedHash, EncryptedObjectStore? expectedStore,
  }) async {
    _beginOperation();
    try {
      final changed = await _vault.moveNote(from, to, expectedHash: expectedHash, expectedStore: expectedStore);
      if (expectedStore != null && !identical(_vault.store, expectedStore)) {
        throw StateError('Хранилище было переключено');
      }
      final destination = to.toLowerCase().endsWith('.md') ? to : '$to.md';
      if (from.startsWith('Archive/') != destination.startsWith('Archive/')) {
        await _captureLife('archive', destination, oldPath: from);
      }
      await onVaultChanged?.call();
      final engine = _engine;
      if (engine == null) return;
      try {
        await engine.synchronizeMove(from, destination);
        for (final path in changed.where((path) => path != destination)) {
          await engine.synchronizeFile(path);
        }
      } catch (exception, stackTrace) {
        error = exception.toString();
        AppLog.error('Editor', 'Перемещение сохранено локально', exception, stackTrace);
        _showNotice('Перемещено локально · WebDAV не обновлён', isError: true);
      }
    } finally {
      _endOperation();
    }
  }

  Future<void> deleteEditedNote(String path, {
    required String expectedHash,
    required EncryptedObjectStore expectedStore,
  }) => _deleteNote(path, expectedHash: expectedHash, expectedStore: expectedStore);

  Future<void> deleteNote(String path) => _deleteNote(path);

  Future<void> _deleteNote(String path, {
    String? expectedHash, EncryptedObjectStore? expectedStore,
  }) async {
    _beginOperation();
    try {
      if (expectedStore != null) {
        await _vault.deleteLocalIfUnchanged(path, expectedHash: expectedHash!, expectedStore: expectedStore);
        if (!identical(_vault.store, expectedStore)) throw StateError('Хранилище было переключено');
      } else {
        await _vault.deleteLocal(path);
      }
      await onVaultChanged?.call();
      final engine = _engine;
      if (engine == null) return;
      try {
        await engine.synchronizeDelete(path);
      } catch (exception, stackTrace) {
        error = exception.toString();
        AppLog.error('Editor', 'Удаление сохранено в outbox: $path', exception, stackTrace);
      }
    } finally {
      _endOperation();
    }
  }

  Future<void> close() async {
    // Block new local work synchronously before waiting for outstanding I/O.
    // configure() explicitly opens the next (or restored) workspace.
    _closingWorkspace = true;
    _retryTimer?.cancel();
    _retryTimer = null;
    await _lifeQueue;
    final engine = _engine;
    _engine = null;
    _engineStore = null;
    outboxQuarantineCount=0;
    currentAttachmentPolicy = null;
    attachmentPolicyRevision++;
    notifyListeners();
    await engine?.close();
  }

  Future<void> retry(String path) => _engine?.retry(path) ?? Future.value();

  Future<void> retryPending({bool automatic=false}) =>
      _engine?.retryPending(automatic:automatic) ?? Future.value();

  Future<void> recoverCacheFromWebDav() async {
    final profile = activeProfile;
    if (profile == null) throw StateError('WebDAV не настроен');
    _beginOperation();
    error = null;
    try {
      await close();
      await _vault.recoverFromWebDav(profile);
      configure(profile);
      syncMessage = 'Кеш безопасно восстановлен с WebDAV';
    } catch (exception, stackTrace) {
      error = exception.toString();
      AppLog.error(
        'Recovery',
        'Не удалось восстановить кеш',
        exception,
        stackTrace,
      );
      if (_engine == null) configure(profile);
      rethrow;
    } finally {
      _endOperation();
    }
  }

  void resetForProfile(String message) {
    recentSyncRuns=const [];
    final historyEngine=_engine;
    if(historyEngine!=null)unawaited(_refreshRunHistory(historyEngine));
    _lastFullSyncCancelled=false;
    conflicts = const [];
    syncMessage = message;
    error = null;
    notifyListeners();
  }

  Future<void> _run(String label, Future<void> Function() operation) async {
    _beginOperation();
    error = null;
    try {
      await operation();
    } catch (exception, stackTrace) {
      error = exception.toString();
      AppLog.error('Operation', 'Ошибка: $label', exception, stackTrace);
    } finally {
      _endOperation();
    }
  }

  void _beginOperation() {
    if (_disposed) throw StateError('SyncController is disposed');
    if (_closingWorkspace) throw StateError('Дождитесь открытия хранилища');
    _pendingOperations++;
    notifyListeners();
  }

  void _endOperation() {
    if (_pendingOperations > 0) _pendingOperations--;
    notifyListeners();
  }

  void _showNotice(
    String message, {
    bool isError = false,
    bool inProgress = false,
  }) {
    if (_disposed) return;
    _noticeTimer?.cancel();
    operationNotice = message;
    operationNoticeIsError = isError;
    operationNoticeInProgress = inProgress;
    notifyListeners();
    _noticeTimer = Timer(const Duration(seconds: 4), () {
      operationNotice = null;
      operationNoticeInProgress = false;
      notifyListeners();
    });
  }

  @override
  void notifyListeners() {
    if (!_disposed) super.notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    for(final signal in _fullSyncStops){signal.request();}
    _noticeTimer?.cancel();
    _retryTimer?.cancel();
    onVaultChanged = null;
    onSynchronized = null;
    final engine = _engine;
    _engine = null;
    _engineStore = null;
    engine?.onQueueChanged = null;
    unawaited(engine?.close());
    super.dispose();
  }
}
