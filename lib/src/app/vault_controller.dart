import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:cryptography/cryptography.dart';

import '../core/cache/image_cache_service.dart';
import '../core/crypto/encrypted_object_store.dart';
import '../core/markdown/obsidian_parser.dart';
import '../core/markdown/work_entry_codec.dart';
import '../core/sync/webdav_profile.dart';
import '../core/sync/attachment_policy.dart';
import '../core/sync/webdav_client.dart';
import '../core/sync/storage_capacity_service.dart';
import '../core/sync/sync_models.dart';
import '../core/vault/encrypted_cached_repository.dart';
import '../core/vault/cache_clear_safety.dart';
import '../core/vault/vault_index.dart';
import '../core/vault/vault_models.dart';
import '../core/vault/vault_repository.dart';
import '../core/vault/life_hub.dart';
import '../core/vault/markdown_fences.dart';
import '../shared/app_log.dart';

class VaultController extends ChangeNotifier {
  VaultController()
    : parser = ObsidianParser(),
      workCodec = WorkEntryCodec(),
      index = VaultIndex(ObsidianParser(), WorkEntryCodec());

  final ObsidianParser parser;
  final WorkEntryCodec workCodec;
  VaultIndex index;
  int _indexRefreshSequence = 0;
  int _storeOpenSequence = 0;

  late EncryptedObjectStore store;
  late EncryptedCachedRepository cache;
  late ImageCacheService imageCache;
  List<VaultDocument> documents = const [];
  bool ready = false;
  String? lastRecoveryBackupPath;

  Future<void> initializeLocal({required int imageCacheLimitBytes}) async {
    await _openStore(
      EncryptedObjectStore(),
      imageCacheLimitBytes: imageCacheLimitBytes,
    );
  }

  @visibleForTesting
  Future<void> initializeStoreForTesting(
    EncryptedObjectStore value, {
    int imageCacheLimitBytes = 10 * 1024 * 1024,
  }) => _openStore(value, imageCacheLimitBytes: imageCacheLimitBytes);

  Future<void> activateProfile(
    WebDavProfile profile, {
    required int imageCacheLimitBytes,
    bool migrateLegacy = false,
  }) async {
    await _openStore(
      EncryptedObjectStore(namespace: profile.id, migrateLegacy: migrateLegacy),
      imageCacheLimitBytes: imageCacheLimitBytes,
    );
    AppLog.info('Profiles', 'Открыт локальный vault ${profile.name}');
  }

  Future<void> _openStore(
    EncryptedObjectStore value, {
    required int imageCacheLimitBytes,
  }) async {
    final sequence = ++_storeOpenSequence;
    // Prepare everything without replacing the active workspace. A failed
    // decrypt, cache migration or filesystem access leaves the old vault intact.
    final candidate = EncryptedCachedRepository(value);
    await candidate.initialize();
    final candidateImages = ImageCacheService(
      store: value, vault: candidate, maxBytes: imageCacheLimitBytes,
    );
    await candidateImages.initialize();
    final candidateDocuments = await _readIndexDocuments(candidate, const {});
    final candidateIndex = VaultIndex(ObsidianParser(), WorkEntryCodec());
    candidateIndex.rebuild(candidateDocuments);
    if (sequence != _storeOpenSequence) throw StateError('Открытие хранилища отменено');
    _indexRefreshSequence++;
    store = value;
    cache = candidate;
    imageCache = candidateImages;
    documents = candidateDocuments;
    index = candidateIndex;
    ready = true;
    notifyListeners();
  }

  Future<VaultDocument?> read(String path) => cache.read(path);

  Future<VaultFileMetadata?> fileMetadata(String path)async=>
      (await cache.listMetadata()).where((file)=>file.path==path).firstOrNull;

  Future<void> saveLocal(String path, String source) async {
    AppLog.info('Editor', 'Локальное сохранение $path');
    final repository = cache;
    final current = await repository.read(path);
    await repository.write(
      VaultDocument(
        path: path,
        bytes: parser.encode(source),
        modifiedAt: DateTime.now().toUtc(),
        etag: current?.etag,
      ),
    );
    if (identical(cache, repository)) await refreshIndex();
  }

  Future<String> saveLocalIfUnchanged(
    String path, String source, {
    required String? expectedHash,
    required EncryptedObjectStore expectedStore,
  }) async {
    if (!identical(store, expectedStore)) {
      throw StateError('Хранилище было переключено');
    }
    final repository = cache;
    final current = await repository.read(path);
    if (current == null ? expectedHash != null :
        expectedHash == null || expectedHash.isEmpty || current.contentHash != expectedHash) {
      throw NoteRevisionChanged();
    }
    final bytes = parser.encode(source);
    final hash = base64UrlEncode((await Sha256().hash(bytes)).bytes);
    if (!identical(store, expectedStore)) {
      throw StateError('Хранилище было переключено');
    }
    final replaced = await repository.replaceIfUnchanged(
      VaultDocument(path: path, bytes: bytes, modifiedAt: DateTime.now().toUtc(), etag: current?.etag),
      expectedHash,
    );
    if (!replaced) throw NoteRevisionChanged();
    if (identical(cache, repository)) await refreshIndex();
    return hash;
  }

  Future<void> saveBytes(String path, Uint8List bytes) async {
    final repository = cache;
    final current = await repository.read(path);
    await repository.write(
      VaultDocument(
        path: path,
        bytes: bytes,
        modifiedAt: DateTime.now().toUtc(),
        etag: current?.etag,
      ),
    );
    if (identical(cache, repository)) await refreshIndex();
  }

  Future<void> createAttachment(String path, Uint8List bytes, {
    required EncryptedObjectStore expectedStore,
  }) async {
    if (!identical(store, expectedStore)) throw StateError('Хранилище было переключено');
    if (!AttachmentPolicy.safePath(path)) throw StateError('Некорректный путь вложения');
    final repository = cache;
    await repository.createExclusive(VaultDocument(path: path, bytes: bytes, modifiedAt: DateTime.now().toUtc()));
    if (identical(cache, repository)) await refreshIndex();
  }

  Future<void> deleteLocal(String path) async {
    final repository = cache;
    await repository.delete(path);
    if (identical(cache, repository)) await refreshIndex();
  }

  Future<void> deleteLocalIfUnchanged(String path, {
    required String expectedHash,
    required EncryptedObjectStore expectedStore,
  }) async {
    if (!identical(store, expectedStore)) throw StateError('Хранилище было переключено');
    final repository = cache;
    if (expectedHash.isEmpty || !await repository.deleteIfUnchanged(path, expectedHash)) {
      throw const NoteRevisionChanged();
    }
    if (identical(cache, repository)) await refreshIndex();
  }

  Future<List<String>> moveNote(String from, String to, {
    String? expectedHash, EncryptedObjectStore? expectedStore,
  }) async {
    if (expectedStore != null && !identical(store, expectedStore)) {
      throw StateError('Хранилище было переключено');
    }
    if (!to.toLowerCase().endsWith('.md')) to = '$to.md';
    final repository = cache;
    // Freeze the link resolution context before the old path disappears.
    final before = VaultIndex(parser, workCodec)..rebuild([...documents]);
    final changed = <String>[];
    await repository.beginBatch();
    try {
      if (!identical(cache, repository)) throw StateError('Хранилище было переключено');
      await repository.move(from, to, expectedContentHash: expectedHash);
      changed.add(to);
      for (final snapshot in before.notes.where((item) => item.document.path != from)) {
        // Never construct a replacement from the stale in-memory index.
        // Another editor may have saved a new paragraph since indexing.
        for (var attempt = 0; attempt < 2; attempt++) {
          final current = await repository.read(snapshot.document.path);
          if (current == null || current.contentHash == null) break;
          final note = parser.parse(current);
          final rewritten = _rewriteLinks(note, from, to, before);
          if (rewritten == current.text) break;
          final replaced = await repository.replaceIfUnchanged(
            VaultDocument(path: current.path, bytes: parser.encode(rewritten),
              modifiedAt: DateTime.now().toUtc(), etag: current.etag),
            current.contentHash,
          );
          if (replaced) {
            changed.add(current.path);
            break;
          }
          if (attempt == 1) {
            AppLog.warning('Editor', 'Ссылка не изменена: заметка редактируется');
          }
        }
      }
    } finally {
      await repository.endBatch();
    }
    if (identical(cache, repository)) await refreshIndex();
    return changed;
  }

  String _rewriteLinks(ParsedNote source, String from, String to, VaultIndex before) =>
      transformOutsideMarkdownCode(source.document.text, (prose) {
        var text = prose.replaceAllMapped(
          RegExp(r'(!?\[\[)([^\]|#]+)(#[^\]|]+)?(\|[^\]]+)?(\]\])'),
          (match) {
            final resolved = before.resolveLink(
              match.group(2)!,
              fromPath: source.document.path,
            );
            if (resolved?.document.path != from) return match.group(0)!;
            final target = to.replaceFirst(RegExp(r'\.md$'), '');
            return '${match.group(1)}$target${match.group(3) ?? ''}${match.group(4) ?? ''}${match.group(5)}';
          },
        );
        text = text.replaceAllMapped(
          RegExp(r'(!?\[[^\]]*\]\()([^)#]+)(#[^)]*)?(\))'),
          (match) {
            final raw = match.group(2)!;
            if (Uri.tryParse(raw)?.hasScheme ?? false) return match.group(0)!;
            final resolved = before.resolveLink(raw, fromPath: source.document.path);
            if (resolved?.document.path != from) return match.group(0)!;
            return '${match.group(1)}$to${match.group(3) ?? ''}${match.group(4)}';
          },
        );
        return text;
      });

  Future<void> refreshIndex() async {
    final repository = cache;
    final sequence = ++_indexRefreshSequence;
    final next = await _readIndexDocuments(repository, {for (final file in documents) file.path: file});
    if (sequence != _indexRefreshSequence || !identical(repository, cache)) return;
    index.rebuild(next);
    documents = next;
    notifyListeners();
  }

  Future<List<VaultDocument>> _readIndexDocuments(
    EncryptedCachedRepository repository, Map<String,VaultDocument> previous,
  ) async {
    // Decrypt changed text/metadata only. Attachment bytes remain available
    // through read(path), rather than being held in every rebuilt UI index.
    final next = <VaultDocument>[];
    for (final item in await repository.listMetadata()) {
      final path = item.path.toLowerCase();
      final needsContent =
          path.endsWith('.md') ||
          path.endsWith('.base') ||
          path == '.pavel-vault/reports-layout.v1.json' ||
          path.endsWith('/echo mini.json');
      final old = previous[item.path];
      if (!needsContent) {
        next.add(
          VaultDocument(
            path: item.path,
            bytes: Uint8List(0),
            modifiedAt:
                item.modifiedAt ?? DateTime.fromMillisecondsSinceEpoch(0),
            etag: item.etag,
            contentHash: item.contentHash,
            metadataOnly: true,
            remoteOnly: item.remoteOnly,
          ),
        );
      } else if (old != null &&
          !old.metadataOnly &&
          item.contentHash != null &&
          old.contentHash == item.contentHash &&
          old.modifiedAt == item.modifiedAt &&
          old.etag == item.etag) {
        next.add(old);
      } else {
        final file = await repository.read(item.path);
        if (file != null) next.add(file);
      }
    }
    return next;
  }

  // Serialize technical journals per workspace, including initial device ID
  // generation. A different workspace never inherits an earlier pending write.
  final _lifeWriteTails = Expando<Future<void>>('life-log-per-store');

  Future<String?> recordLifeFileEvent({
    required String type,
    required String path,
    String oldPath = '',
  }) {
    if (!ready) return Future.value(null);
    final originStore = store, originCache = cache;
    final previous = _lifeWriteTails[originStore] ?? Future<void>.value();
    final pending = previous.then((_) => _recordLifeFileEvent(
      originStore, originCache, type: type, path: path, oldPath: oldPath,
    ));
    _lifeWriteTails[originStore] = pending.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return pending;
  }

  Future<String?> _recordLifeFileEvent(
    EncryptedObjectStore originStore,
    EncryptedCachedRepository repository, {
    required String type,
    required String path,
    required String oldPath,
  }) async {
    bool current() => ready && identical(store, originStore) && identical(cache, repository);
    if (!current() ||
        !path.toLowerCase().endsWith('.md') ||
        path.startsWith('Resources/Лог жизни/') ||
        path.startsWith('Resources/Журнал действий/') ||
        path.startsWith('$musicFolder/Статусы/') ||
        path == careJournalPath) {
      return null;
    }
    final settings = await originStore.read('__vellum_life_log_settings_v1__');
    if (!current()) return null;
    var excludes = <String>[];
    if (settings != null) {
      try {
        final json = jsonDecode(utf8.decode(settings)) as Map;
        excludes = (json['exclude'] as List? ?? []).map((v) => v.toString()).toList();
      } catch (_) {}
    }
    final isArchive = path.startsWith('Archive/');
    final wasArchive = oldPath.startsWith('Archive/');
    if (type == 'archive') {
      if (isArchive == wasArchive || lifeExcluded(isArchive ? oldPath : path, excludes)) return null;
    } else if (lifeExcluded(path, excludes)) {
      return null;
    }
    const deviceKey = '__vellum_life_device_v1__';
    var bytes = await originStore.read(deviceKey);
    if (!current()) return null;
    if (bytes == null) {
      final random = Random.secure();
      bytes = Uint8List.fromList(utf8.encode(
        'vellum-${List.generate(12, (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0')).join()}',
      ));
      if (!current()) return null;
      await originStore.write(deviceKey, bytes);
    }
    if (!current()) return null;
    final device = utf8.decode(bytes);
    if (!RegExp(r'^[a-zA-Z0-9-]{8,90}$').hasMatch(device)) return null;
    final now = DateTime.now();
    final journal = '$lifeTechnicalFolder/${lifeDay(now)}-$device.md';
    final title = type == 'archive'
        ? '${isArchive ? "Архивировано" : "Восстановлено из архива"} · ${path.split('/').last}'
        : 'Правка · ${path.split('/').last}';
    final line = jsonEncode({
      'id': lifeNewId(now, prefix: '$device-'),
      'type': type, 'path': path, 'oldPath': oldPath,
      'title': title, 'at': now.toUtc().toIso8601String(), 'device': device,
    });
    for (var attempt=0;attempt<5;attempt++) {
      if (!current()) return null;
      final existing = await repository.read(journal);
      if (!current()) return null;
      if (existing?.remoteOnly == true || existing?.metadataOnly == true) {
        throw StateError('Сначала загрузите технический журнал');
      }
      final source = existing?.text ?? '';
      if (type == 'edit') {
        for (final raw in source.split('\n').where((v) => v.startsWith('{'))) {
          try {
            final row = jsonDecode(raw) as Map;
            final at = DateTime.tryParse(row['at']?.toString() ?? '');
            if (row['type'] == 'edit' && row['path'] == path && at != null &&
                !now.isBefore(at) && now.difference(at) < const Duration(minutes:5)) { return null; }
          } catch (_) {}
        }
      }
      final end = source.lastIndexOf('\n```');
      if (source.isNotEmpty && end < 0) throw StateError('Некорректный технический журнал');
      final updated = source.isEmpty
          ? '# События устройства\n\n```jsonl\n$line\n```\n'
          : '${source.substring(0,end)}\n$line${source.substring(end)}';
      final hash = existing == null ? null : existing.contentHash ??
          base64UrlEncode((await Sha256().hash(existing.bytes)).bytes);
      if (!current()) return null;
      final saved = await repository.replaceIfUnchanged(
        VaultDocument(path:journal,bytes:parser.encode(updated),
          modifiedAt:now.toUtc(),etag:existing?.etag),
        hash,
      );
      if (!current()) return null;
      if (saved) {
        await refreshIndex();
        return current() ? journal : null;
      }
    }
    throw StateError('Технический журнал изменяется параллельно; запись не сохранена');
  }

  Future<void> clearCurrent({required int imageCacheLimitBytes}) async {
    final sourceStore = store;
    final repository = cache;
    final sourceImages = imageCache;
    final verified = await verifiedDisposableRevisions(sourceStore, repository);
    if (!identical(store, sourceStore) || !identical(cache, repository)) {
      throw StateError('Хранилище было переключено');
    }
    try {
      // Only remove byte-identical verified payloads. Never clear the entire
      // store: drafts/preferences/receipts and a concurrently created note
      // must survive even if they appeared after the preflight.
      await removeVerifiedCachePayloads(repository, verified);
      await sourceImages.clear();
    } finally {
      if (identical(cache, repository)) await refreshIndex();
    }
  }

  Future<void> verifyCacheIntegrity() async {
    await cache.verifyIntegrity();
    await refreshIndex();
  }

  Future<void> recoverFromWebDav(
    WebDavProfile profile, {
    WebDavClient? client,
    StorageCapacityService capacity = const StorageCapacityService(),
  }) async {
    final remote = client ?? WebDavClient(profile.credentials);
    final entries = (await remote.listTree())
        .where(
          (item) => !item.isDirectory && !isInternalVaultStoreKey(item.path),
        )
        .toList(growable: false);
    final oldStore = store;
    final outboxBytes = await oldStore.read('__sync_outbox_v1__');
    var pending = const <SyncQueueEntry>[];
    if (outboxBytes != null) {
      pending = (jsonDecode(utf8.decode(outboxBytes)) as List<Object?>)
          .map(
            (raw) =>
                SyncQueueEntry.fromJson(Map<String, Object?>.from(raw! as Map)),
          )
          .where(
            (item) =>
                !isInternalVaultStoreKey(item.path) &&
                (item.destinationPath == null ||
                    !isInternalVaultStoreKey(item.destinationPath!)),
          )
          .toList(growable: false);
    }
    final remotePaths = entries.map((item) => item.path).toSet();
    var queuedNewBytes = 0;
    for (final item in pending.where(
      (item) => item.kind != SyncOperationKind.delete,
    )) {
      final localPath = item.kind == SyncOperationKind.move
          ? item.destinationPath
          : item.path;
      if (localPath == null || remotePaths.contains(localPath)) continue;
      final local = await cache.read(localPath);
      if (local == null) {
        throw StateError('Не удалось прочитать локальное изменение $localPath');
      }
      queuedNewBytes += local.bytes.length;
    }
    final remoteBytes = entries.fold<int>(0, (sum, item) => sum + item.size);
    final payloadBytes = remoteBytes + queuedNewBytes;
    final required =
        payloadBytes + (payloadBytes ~/ 10).clamp(128 * 1024 * 1024, 1 << 62);
    final available = await capacity.availableBytes(store.rootPath);
    if (available != null && available < required) {
      throw InsufficientSpaceException(
        requiredBytes: required,
        availableBytes: available,
        location: 'восстановление кеша',
      );
    }

    final stagingStore = await oldStore.createStaging();
    String? backupPath;
    try {
      final staging = EncryptedCachedRepository(stagingStore);
      await staging.initialize();
      await staging.beginBatch();
      try {
        for (final entry in entries) {
          final bytes = await remote.download(entry.path);
          if (entry.size > 0 && bytes.length != entry.size) {
            throw StateError(
              'Размер ${entry.path} не совпадает: ${bytes.length} вместо ${entry.size}',
            );
          }
          await staging.write(
            VaultDocument(
              path: entry.path,
              bytes: bytes,
              modifiedAt: entry.modifiedAt,
              etag: entry.etag,
            ),
          );
        }

        if (outboxBytes != null) {
          for (final item in pending) {
            switch (item.kind) {
              case SyncOperationKind.delete:
                await staging.delete(item.path);
                break;
              case SyncOperationKind.move:
                final destination = item.destinationPath;
                if (destination == null) {
                  throw StateError(
                    'У MOVE ${item.path} отсутствует новый путь',
                  );
                }
                final local = await cache.read(destination);
                if (local == null) {
                  throw StateError(
                    'Не удалось сохранить перемещённый файл $destination; восстановление отменено',
                  );
                }
                await staging.write(local);
                await staging.delete(item.path);
                break;
              case SyncOperationKind.upload:
                final local = await cache.read(item.path);
                if (local == null) {
                  throw StateError(
                    'Не удалось сохранить локальное изменение ${item.path}; восстановление отменено',
                  );
                }
                await staging.write(local);
                break;
            }
          }
          await stagingStore.write(
            '__sync_outbox_v1__',
            Uint8List.fromList(
              utf8.encode(
                jsonEncode(pending.map((item) => item.toJson()).toList()),
              ),
            ),
          );
        }
        for (final key in await oldStore.keys()) {
          if (!key.startsWith('__draft_v1__:') &&
              !isLocalVaultPreferenceKey(key)) {
            continue;
          }
          final bytes = await oldStore.read(key);
          if (bytes != null) await stagingStore.write(key, bytes);
        }
      } finally {
        await staging.endBatch();
      }
      await staging.verifyIntegrity();
      for (final entry in await staging.list()) {
        if (await staging.read(entry.path) == null) {
          throw StateError('Не удалось проверить ${entry.path}');
        }
        if (entry.isMarkdown) parser.validate(entry);
      }
      backupPath = await oldStore.replaceWith(stagingStore);
      lastRecoveryBackupPath = backupPath;
      cache = EncryptedCachedRepository(oldStore);
      await cache.initialize();
      imageCache = ImageCacheService(
        store: oldStore,
        vault: cache,
        maxBytes: imageCache.maxBytes,
      );
      await imageCache.initialize();
      await refreshIndex();
    } catch (_) {
      if (backupPath != null) {
        await oldStore.rollbackFrom(backupPath);
        lastRecoveryBackupPath = null;
        cache = EncryptedCachedRepository(oldStore);
        await cache.initialize();
      } else {
        await stagingStore.destroy();
      }
      rethrow;
    }
  }
}
