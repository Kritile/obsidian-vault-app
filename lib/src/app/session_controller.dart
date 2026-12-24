// Named public constructor arguments intentionally initialize private fields.
// ignore_for_file: prefer_initializing_formals

import 'dart:async';

import 'package:flutter/foundation.dart';

import '../core/crypto/credential_store.dart';
import '../core/crypto/encrypted_object_store.dart';
import '../core/vault/cache_clear_safety.dart';
import '../core/vault/encrypted_cached_repository.dart';
import '../core/sync/webdav_client.dart';
import '../core/sync/sync_run_summary.dart';
import '../core/sync/attachment_policy.dart';
import '../core/sync/webdav_profile.dart';
import '../shared/app_log.dart';
import 'report_controller.dart';
import 'settings_controller.dart';
import 'sync_controller.dart';
import 'task_controller.dart';
import 'vault_controller.dart';

class SessionController extends ChangeNotifier {
  SessionController({
    required CredentialStore credentials,
    required VaultController vault,
    required SyncController sync,
    required SettingsController settings,
    required ReportController reports,
    TaskController? tasks,
  }) : _credentials = credentials,
       _vault = vault,
       _sync = sync,
       _settings = settings,
       _reports = reports,
       _tasks = tasks {
    _sync.onVaultChanged = () async {
      await _reports.refresh();
      await _reports.ensurePeriodicReports();
      await _tasks?.reconcileNotifications();
    };
    _sync.onSynchronized = _markLastSync;
  }

  final CredentialStore _credentials;
  final VaultController _vault;
  final SyncController _sync;
  final SettingsController _settings;
  final ReportController _reports;
  final TaskController? _tasks;
  Timer? _lockTimer;
  DateTime? _backgroundedAt;

  bool initialized = false;
  bool busy = false;
  bool locked = false;
  bool _hasConfiguredPin = false;
  bool get hasConfiguredPin => _hasConfiguredPin;
  String? error;
  SyncRunSummary? lastConnectionSummary;
  Duration autoLockDelay = const Duration(minutes: 5);
  List<WebDavProfile> webDavProfiles = const [];
  String? activeProfileId;

  WebDavProfile? get activeProfile =>
      webDavProfiles.where((item) => item.id == activeProfileId).firstOrNull;
  WebDavCredentials? get webDav => activeProfile?.credentials;
  bool get localWorkspaceActive => activeProfileId == localWorkspaceId;

  /// The local workspace has its own encrypted default cache. Neither this
  /// operation nor a later remote switch copies or merges notes across stores.
  Future<void> startLocalWorkspace({
    required String pin,
    bool syncCurrent = true,
  }) async {
    if (locked) throw StateError('Сначала разблокируйте Vellum');
    if (localWorkspaceActive) return;
    if (busy || _sync.busy) throw StateError('Дождитесь окончания операции');
    final previous = activeProfile;
    if (previous != null && syncCurrent) {
      await _sync.synchronize();
      _throwIfSyncFailed();
    }
    await _run('Открытие локального хранилища', () async {
      final existingPin = await _credentials.hasPin;
      if (!existingPin && !RegExp(r'^\d{4,}$').hasMatch(pin)) {
        throw const FormatException('PIN должен содержать не менее 4 цифр');
      }
      if (!existingPin) await _credentials.savePin(pin);
      _hasConfiguredPin = true;
      if (_sync.busy) throw StateError('Дождитесь окончания операции');
      await _sync.close();
      try {
        if (previous != null || !_vault.ready) {
          await _vault.initializeLocal(
            imageCacheLimitBytes: _settings.imageCacheLimitBytes,
          );
        }
        await _credentials.setActiveProfile(localWorkspaceId);
      } catch (_) {
        // Keep the previous remote cache usable if opening the local store
        // or persisting the selection fails.
        if (previous != null) {
          await _vault.activateProfile(
            previous,
            imageCacheLimitBytes: _settings.imageCacheLimitBytes,
          );
          _sync.configure(previous);
        }
        rethrow;
      }
      activeProfileId = localWorkspaceId;
      _sync.configure(null);
      _sync.resetForProfile('Локальное хранилище; WebDAV отключён');
      _settings.configureProfiles(webDavProfiles, activeProfileId);
      await _reports.refresh();
      await _tasks?.reconcileNotifications();
      markUnlocked();
    });
    if (error != null) throw StateError(error!);
  }

  Future<void> initialize() async {
    AppLog.info('App', 'Инициализация сессии');
    try {
      await _settings.initialize();
      autoLockDelay = await _credentials.readAutoLockDelay();
      _hasConfiguredPin = await _credentials.hasPin;
      locked = _hasConfiguredPin;
      webDavProfiles = await _credentials.readProfiles();
      activeProfileId = await _credentials.readActiveProfileId();
      final active = localWorkspaceActive
          ? null
          : activeProfile ?? webDavProfiles.firstOrNull;
      if (active == null) {
        await _vault.initializeLocal(
          imageCacheLimitBytes: _settings.imageCacheLimitBytes,
        );
        if (localWorkspaceActive) _sync.configure(null);
      } else {
        activeProfileId = active.id;
        await _vault.activateProfile(
          active,
          imageCacheLimitBytes: _settings.imageCacheLimitBytes,
          migrateLegacy: true,
        );
        _sync.configure(active);
      }
      _settings.configureProfiles(webDavProfiles, activeProfileId);
      await _reports.refresh();
      if (active != null) await _reports.ensurePeriodicReports();
      await _tasks?.initializeNotifications();
    } catch (exception, stackTrace) {
      error = exception.toString();
      AppLog.error('App', 'Ошибка инициализации сессии', exception, stackTrace);
    } finally {
      initialized = true;
      notifyListeners();
    }
  }

  Future<void> connect({
    required Uri url,
    required String username,
    required String password,
    required String pin,
    AttachmentOfflineMode offlineMode = AttachmentOfflineMode.full,
  }) async {
    if (busy || _sync.busy) throw StateError('Дождитесь окончания операции');
    await _run('Проверка подключения WebDAV', () async {
      if (locked) throw StateError('Сначала разблокируйте Vellum');
      final existingPin = await _credentials.hasPin;
      if (!existingPin && !RegExp(r'^\d{4,}$').hasMatch(pin)) {
        throw const FormatException('PIN должен содержать не менее 4 цифр');
      }
      final credentials = WebDavCredentials(
        baseUrl: url,
        username: username,
        password: password,
      );
      await _validateRemote(credentials);
      final profile = WebDavProfile(
        id: 'profile-${DateTime.now().microsecondsSinceEpoch}',
        name: url.host,
        baseUrl: url,
        username: username,
        password: password,
      );
      if (!existingPin) await _credentials.savePin(pin);
      _hasConfiguredPin = true;
      await _credentials.saveProfile(profile);
      webDavProfiles = [...webDavProfiles, profile];
      await _activateProfile(profile);
      await _credentials.setActiveProfile(profile.id);
      await _sync.setAttachmentPolicy(AttachmentPolicy(mode: offlineMode));
      markUnlocked();
      await _sync.synchronize();
    });
  }

  Future<WebDavProfile> saveWebDavProfile({
    String? id,
    required String name,
    required Uri url,
    required String username,
    required String password,
    bool activate = false,
    AttachmentOfflineMode offlineMode = AttachmentOfflineMode.full,
  }) async {
    if (locked) throw StateError('Сначала разблокируйте Vellum');
    if (busy || _sync.busy) throw StateError('Дождитесь окончания операции');
    if (activate && webDav != null && activeProfileId != id) {
      await _sync.synchronize();
      _throwIfSyncFailed();
    }
    if (busy || _sync.busy) throw StateError('Дождитесь окончания операции');
    final profile = WebDavProfile(
      id: id ?? 'profile-${DateTime.now().microsecondsSinceEpoch}',
      name: name.trim().isEmpty ? url.host : name.trim(),
      baseUrl: url,
      username: username,
      password: password,
      lastSyncAt: webDavProfiles
          .where((item) => item.id == id)
          .firstOrNull
          ?.lastSyncAt,
    );
    await _run('Проверка WebDAV-профиля', () async {
      await _validateRemote(profile.credentials);
      await _credentials.saveProfile(profile);
      webDavProfiles = [
        ...webDavProfiles.where((item) => item.id != profile.id),
        profile,
      ];
      if (activate ||
          activeProfileId == null ||
          activeProfileId == profile.id) {
        await _activateProfile(profile);
        if (id == null) {
          await _sync.setAttachmentPolicy(AttachmentPolicy(mode: offlineMode));
        }
        await _credentials.setActiveProfile(profile.id);
      } else if (id == null && offlineMode != AttachmentOfflineMode.full) {
        final store = EncryptedObjectStore(namespace: profile.id);
        await store.initialize();
        await store.write(
          AttachmentPolicy.storeKey,
          AttachmentPolicy(mode: offlineMode).encode(),
        );
      }
    });
    if (error != null) throw StateError(error!);
    if (activeProfileId == profile.id) await _sync.synchronize();
    return profile;
  }

  Future<void> _validateRemote(WebDavCredentials credentials) async {
    final started=DateTime.now().toUtc(),elapsed=Stopwatch()..start();
    lastConnectionSummary=null;
    WebDavClient? client;
    try {
      client=WebDavClient(credentials);
      await client.probeVaultAccess();
      lastConnectionSummary=SyncRunSummary(startedAt:started,elapsed:elapsed.elapsed,outcome:SyncRunOutcome.completed);
    } catch (error) {
      lastConnectionSummary=SyncRunSummary.failure(started,elapsed.elapsed,error);
      rethrow;
    } finally {
      client?.close();
    }
  }

  /// With syncCurrent=false, open only the target's local cache. No initial
  /// synchronization is attempted on either workspace; queued writes are retained.
  Future<void> switchWebDavProfile(String id, {bool syncCurrent = true}) async {
    if (locked) throw StateError('Сначала разблокируйте Vellum');
    if (id == activeProfileId) return;
    if (busy || _sync.busy) throw StateError('Дождитесь окончания операции');
    final target = webDavProfiles.where((item) => item.id == id).first;
    if (syncCurrent && webDav != null) {
      await _sync.synchronize();
      _throwIfSyncFailed();
    }
    if (busy || _sync.busy) throw StateError('Дождитесь окончания операции');
    await _run('Переключение хранилища', () async {
      await _activateProfile(target);
      await _credentials.setActiveProfile(target.id);
      _sync.resetForProfile(syncCurrent ? 'Выбрано хранилище ${target.name}' : 'Открыт локальный кеш ${target.name}');
    });
    if (error != null) throw StateError(error!);
    if (syncCurrent) await _sync.synchronize();
  }

  Future<void> clearCurrentOfflineCache({
    required String expectedProfileId,
    required EncryptedObjectStore expectedStore,
  }) async {
    final profile = activeProfile;
    bool valid() => !locked && profile != null &&
        activeProfileId == expectedProfileId && profile.id == expectedProfileId &&
        _vault.ready && identical(_vault.store, expectedStore);
    if (!valid() || busy || _sync.busy) throw StateError('Хранилище недоступно или выполняется операция');
    await _run('Очистка офлайн-кеша', () async {
      await _sync.synchronize();
      _throwIfSyncFailed();
      if (_sync.queue.isNotEmpty) throw StateError('Есть незавершённые операции синхронизации');
      if (!valid()) throw StateError('Хранилище было переключено или заблокировано');
      try {
        await _sync.close();
        if (!valid() || _sync.queue.isNotEmpty) {
          throw StateError('Очистка отменена: есть незавершённые операции');
        }
        await _settings.clearCurrentVaultCache();
      } finally {
        if (_vault.ready && identical(_vault.store, expectedStore) && activeProfileId == expectedProfileId) {
          _sync.configure(profile);
        }
      }
    });
    if (error != null) throw StateError(error!);
  }

  Future<void> clearInactiveOfflineCaches({
    required String? expectedProfileId,
    required EncryptedObjectStore expectedStore,
  }) async {
    if (locked || busy || _sync.busy || !_vault.ready ||
        activeProfileId != expectedProfileId || !identical(_vault.store, expectedStore)) {
      throw StateError('Хранилище недоступно или выполняется операция');
    }
    await _run('Очистка неактивных хранилищ', () async {
      await _settings.clearInactiveVaultCaches();
    });
    if (error != null) throw StateError(error!);
  }

  Future<void> deleteWebDavProfile(
    String id, {
    required bool deleteCache,
  }) async {
    if (locked || busy || _sync.busy) throw StateError('Хранилище недоступно или выполняется операция');
    if (!webDavProfiles.any((p) => p.id == id)) throw StateError('Профиль не найден');
    if (id == activeProfileId) {
      final replacement = webDavProfiles.where((item) => item.id != id).firstOrNull;
      if (replacement == null) throw StateError('Нельзя удалить единственное активное хранилище');
      await switchWebDavProfile(replacement.id);
    }
    if (locked || busy || _sync.busy || id == activeProfileId) {
      throw StateError('Удаление отменено');
    }
    await _run('Удаление профиля', () async {
      if (deleteCache) {
        final store = EncryptedObjectStore(namespace: id);
        final repository = EncryptedCachedRepository(store);
        await repository.initialize();
        // User chose cache deletion explicitly, but unverified data/drafts
        // must never be destroyed as if they were merely a cache.
        await verifiedDisposableRevisions(store, repository);
        if (locked || id == activeProfileId) throw StateError('Удаление отменено');
        await store.clear();
      }
      await _credentials.deleteProfile(id);
      webDavProfiles = webDavProfiles.where((item) => item.id != id).toList(growable:false);
      _settings.configureProfiles(webDavProfiles, activeProfileId);
      notifyListeners();
    });
    if (error != null) throw StateError(error!);
  }

  Future<void> _activateProfile(WebDavProfile profile) async {
    if (_sync.busy) throw StateError('Дождитесь окончания операции');
    final previous = _sync.activeProfile;
    final hadVault = _vault.ready;
    await _sync.close();
    try {
      await _vault.activateProfile(
        profile,
        imageCacheLimitBytes: _settings.imageCacheLimitBytes,
      );
    } catch (_) {
      if (hadVault) _sync.configure(previous);
      rethrow;
    }
    activeProfileId = profile.id;
    _sync.configure(profile);
    _settings.configureProfiles(webDavProfiles, activeProfileId);
    await _reports.refresh();
    notifyListeners();
  }

  Future<void> _markLastSync(DateTime value) async {
    final active = activeProfile;
    if (active == null) return;
    final updated = active.copyWith(lastSyncAt: value);
    await _credentials.saveProfile(updated);
    webDavProfiles = [
      for (final profile in webDavProfiles)
        if (profile.id == updated.id) updated else profile,
    ];
    _settings.configureProfiles(webDavProfiles, activeProfileId);
    notifyListeners();
  }

  void _throwIfSyncFailed() {
    if(_sync.lastFullSyncCancelled){
      throw StateError('Синхронизация остановлена. Действие отменено без очистки данных.');
    }
    if (_sync.error != null || _sync.conflicts.isNotEmpty) {
      throw StateError(
        _sync.error ?? 'Перед переключением необходимо разрешить конфликты',
      );
    }
  }

  Future<void> _run(String label, Future<void> Function() operation) async {
    busy = true;
    error = null;
    notifyListeners();
    try {
      await operation();
    } catch (exception, stackTrace) {
      error = exception.toString();
      AppLog.error('Session', 'Ошибка: $label', exception, stackTrace);
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  Future<bool> unlock({String? pin}) async {
    final service = AppLockService(_credentials);
    final success = pin == null
        ? await service.unlockWithSystem()
        : await service.unlockWithPin(pin);
    if (success) markUnlocked();
    return success;
  }

  void markUnlocked() {
    _lockTimer?.cancel();
    _backgroundedAt = null;
    if (!locked) return;
    locked = false;
    notifyListeners();
  }

  void enterBackground() {
    if (locked || _backgroundedAt != null) return;
    _backgroundedAt = DateTime.now();
    _scheduleLock();
  }

  void resume() {
    final backgroundedAt = _backgroundedAt;
    _lockTimer?.cancel();
    _lockTimer = null;
    _backgroundedAt = null;
    unawaited(_sync.retryPending(automatic:true));
    if (backgroundedAt != null &&
        DateTime.now().difference(backgroundedAt) >= autoLockDelay) {
      lock();
    }
  }

  Future<void> setAutoLockDelay(Duration value) async {
    autoLockDelay = value;
    await _credentials.saveAutoLockDelay(value);
    if (_backgroundedAt != null && !locked) _scheduleLock();
    notifyListeners();
  }

  void lock() {
    _lockTimer?.cancel();
    _lockTimer = null;
    _backgroundedAt = null;
    if (locked) return;
    locked = true;
    notifyListeners();
  }

  void _scheduleLock() {
    _lockTimer?.cancel();
    final started = _backgroundedAt;
    if (started == null) return;
    final remaining = autoLockDelay - DateTime.now().difference(started);
    if (remaining <= Duration.zero) {
      lock();
    } else {
      _lockTimer = Timer(remaining, lock);
    }
  }

  @override
  void dispose() {
    _lockTimer?.cancel();
    super.dispose();
  }
}

extension _FirstOrNull<T> on Iterable<T> {
  T? get firstOrNull => isEmpty ? null : first;
}
