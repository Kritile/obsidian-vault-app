import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

import '../crypto/encrypted_object_store.dart';
import 'vault_models.dart';
import 'vault_repository.dart';
import '../../shared/app_log.dart';

class EncryptedCachedRepository
    implements
        VaultRepository,
        BatchableVaultRepository,
        MetadataVaultRepository,
        RemoteCatalogueVaultRepository,
        ConditionalVaultRepository {
  EncryptedCachedRepository(this._store);
  final EncryptedObjectStore _store;
  static const _manifestKey = '__manifest__';
  static const _manifestBackupKey = '__manifest_backup__';
  static const _batchJournalKey = '__manifest_batch_v1__';
  static const _formatVersion = 2;
  final Map<String, _ManifestItem> _manifest = {};
  var _batchDepth = 0;
  var _manifestDirty = false;
  final _sha256 = Sha256();
  final Set<String> _writingPaths = {};
  final Map<String, Future<void>> _writeTails = {};

  Future<void> initialize({bool verifyIntegrity = false}) async {
    await _store.initialize();
    final loaded = await _loadManifest();
    _manifest.addAll(loaded.entries);
    final before = _manifest.length;
    _manifest.removeWhere((path, _) => isInternalVaultStoreKey(path));
    final internalEntriesRemoved = before != _manifest.length;
    final journalPresent = await _safeRead(_batchJournalKey) != null;
    final requiresReconciliation =
        verifyIntegrity ||
        loaded.recoveredFromBackup ||
        loaded.legacy ||
        journalPresent;
    final repaired = requiresReconciliation
        ? await _reconcileWithStoredObjects()
        : false;
    if (loaded.recoveredFromBackup ||
        loaded.legacy ||
        repaired ||
        journalPresent ||
        internalEntriesRemoved) {
      await _saveManifest();
    }
    if (journalPresent) await _store.remove(_batchJournalKey);
    AppLog.info(
      'Cache',
      'Загружен локальный manifest v$_formatVersion: ${_manifest.length} файлов',
    );
  }

  Future<void> verifyIntegrity() async {
    final repaired = await _reconcileWithStoredObjects();
    if (repaired) await _saveManifest();
  }

  @override
  Future<List<VaultFileMetadata>> listMetadata() async {
    // Enumerate encrypted filenames, not payloads. Missing objects are
    // recovered from the server by sync, never interpreted as user deletes.
    final keys = (await _store.keys()).toSet();
    // Interrupted hydration can leave a real payload beside its old
    // catalogue entry. Prefer recoverable bytes and never hide them.
    for (final entry in [..._manifest.entries]) {
      if (entry.value.remoteOnly && keys.contains(entry.key)) {
        await _read(entry.key, saveHash: false);
      }
    }
    if (_manifestDirty && _batchDepth == 0) await _saveManifest();
    return [
      for (final entry in _manifest.entries)
        if (_isVaultObject(entry.key) &&
            (entry.value.remoteOnly || keys.contains(entry.key)))
          VaultFileMetadata(
            path: entry.key,
            contentHash: entry.value.hash,
            size: entry.value.size,
            modifiedAt: entry.value.modifiedAt,
            etag: entry.value.etag,
            remoteOnly: entry.value.remoteOnly,
          ),
    ];
  }

  @override
  Future<List<VaultDocument>> list() async {
    final documents = <VaultDocument>[];
    for (final path in [..._manifest.keys]) {
      final document = await _read(path, saveHash: false);
      if (document != null) documents.add(document);
    }
    if (_manifestDirty && _batchDepth == 0) await _saveManifest();
    documents.sort((a, b) => a.path.compareTo(b.path));
    return documents;
  }

  @override
  Future<VaultDocument?> read(String path) async {
    return _read(path, saveHash: true);
  }

  Future<VaultDocument?> _read(String path, {required bool saveHash}) async {
    if (!_isVaultObject(path)) return null;
    final item = _manifest[path];
    if (item == null) return null;
    Uint8List? bytes;
    try {
      bytes = await _store.read(path);
    } catch (error, stackTrace) {
      AppLog.error(
        'Cache',
        'Повреждён локальный объект $path',
        error,
        stackTrace,
      );
    }
    if (bytes == null) {
      if (item.remoteOnly) return null;
      _manifest.remove(path);
      await _manifestChanged();
      return null;
    }
    var hash = item.hash;
    if (item.remoteOnly || hash == null || item.size == null) {
      hash ??= base64UrlEncode((await _sha256.hash(bytes)).bytes);
      _manifest[path] = item.copyWith(hash: hash, size: bytes.length);
      _manifestDirty = true;
      if (saveHash && _batchDepth == 0) await _saveManifest();
    }
    return VaultDocument(
      path: path,
      bytes: bytes,
      modifiedAt: item.modifiedAt,
      etag: item.etag,
      contentHash: hash,
    );
  }

  Future<T> _serializeWrite<T>(String path, Future<T> Function() action) {
    final prior = _writeTails[path] ?? Future<void>.value();
    final work = prior.then((_) => action());
    final tail = work.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    _writeTails[path] = tail;
    // The returned future preserves failures for its caller; the tail only
    // releases the path for later writes.
    unawaited(
      tail.whenComplete(() {
        if (identical(_writeTails[path], tail)) _writeTails.remove(path);
      }),
    );
    return work;
  }

  @override
  Future<void> write(VaultDocument document, {String? expectedEtag}) =>
      _serializeWrite(
        document.path,
        () => _writeNow(document, expectedEtag: expectedEtag),
      );

  @override
  Future<bool> replaceIfUnchanged(VaultDocument document, String? expectedContentHash) =>
      _serializeWrite(document.path, () async {
        if (!await _matchesContent(document.path, expectedContentHash)) return false;
        await _writeNow(document);
        return true;
      });

  @override
  Future<bool> deleteIfUnchanged(String path, String? expectedContentHash) =>
      _serializeWrite(path, () async {
        if (!await _matchesContent(path, expectedContentHash)) return false;
        await _deleteNow(path);
        return true;
      });

  Future<bool> _matchesContent(String path, String? expectedContentHash) async {
    final current = await _read(path, saveHash: false);
    final actual = current == null
        ? null
        : base64UrlEncode((await _sha256.hash(current.bytes)).bytes);
    return actual == expectedContentHash;
  }

  Future<void> _writeNow(VaultDocument document, {String? expectedEtag}) async {
    if (!_isVaultObject(document.path)) {
      throw ArgumentError('Internal store key is not a vault file');
    }
    if (document.remoteOnly || document.metadataOnly) {
      throw ArgumentError('Cannot write a catalogue or metadata-only document');
    }
    final current = _manifest[document.path];
    if (expectedEtag != null && current?.etag != expectedEtag) {
      throw StateError('Local revision changed for ${document.path}');
    }
    _writingPaths.add(document.path);
    try {
      await _store.write(document.path, document.bytes);
      final hash = base64UrlEncode((await _sha256.hash(document.bytes)).bytes);
      _manifest[document.path] = _ManifestItem(
        document.modifiedAt,
        document.etag,
        hash,
        bytesLength: document.bytes.length,
      );
      await _manifestChanged();
      AppLog.debug(
        'Cache',
        'Сохранён ${document.path} (${document.bytes.length} байт)',
      );
    } finally {
      _writingPaths.remove(document.path);
    }
  }

  Future<void> createExclusive(VaultDocument document) =>
      _serializeWrite(document.path, () async {
        if (!_isVaultObject(document.path)) throw ArgumentError('Internal store key');
        if (_manifest.containsKey(document.path) || await _store.read(document.path) != null) {
          throw VaultPathOccupied(document.path);
        }
        await _writeNow(document);
      });

  @override
  Future<bool> hydrateIfMissing(VaultDocument document) =>
      _serializeWrite(document.path, () async {
        final existing = await _read(document.path, saveHash: true);
        if (existing != null) return false;
        await _writeNow(document);
        return true;
      });

  @override
  Future<bool> rememberRemoteOnly(VaultFileMetadata metadata) async {
    final path = metadata.path;
    if (!_isVaultObject(path)) return false;
    final current = _manifest[path];
    if (_writeTails.containsKey(path) ||
        _writingPaths.contains(path) ||
        (current != null && !current.remoteOnly)) {
      return false;
    }
    final modifiedAt =
        metadata.modifiedAt ??
        DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);
    if (current != null &&
        current.remoteOnly &&
        current.etag == metadata.etag &&
        current.size == metadata.size &&
        current.modifiedAt == modifiedAt) {
      return true;
    }
    _manifest[path] = _ManifestItem(
      modifiedAt,
      metadata.etag,
      null,
      bytesLength: metadata.size,
      remoteOnly: true,
    );
    await _manifestChanged();
    return true;
  }

  @override
  Future<void> forgetRemoteOnly(String path) async {
    if (_manifest[path]?.remoteOnly != true || _writeTails.containsKey(path)) {
      return;
    }
    _manifest.remove(path);
    await _manifestChanged();
  }

  @override
  Future<void> move(String from, String to, {String? expectedEtag, String? expectedContentHash}) {
    if (from == to || !_isVaultObject(from) || !_isVaultObject(to)) {
      return Future<void>.error(ArgumentError('Invalid move paths'));
    }
    // Reserve both paths in a deterministic order, so overlapping moves and
    // writes cannot erase a newly edited source or replace a new destination.
    final first = from.compareTo(to) < 0 ? from : to;
    final second = first == from ? to : from;
    return _serializeWrite(first, () => _serializeWrite(second, () async {
      final document = await _read(from, saveHash: false);
      if (document == null) throw StateError('File does not exist: $from');
      if (expectedEtag != null && document.etag != expectedEtag) {
        throw StateError('Local revision changed for $from');
      }
      if (expectedContentHash != null &&
          base64UrlEncode((await _sha256.hash(document.bytes)).bytes) != expectedContentHash) {
        throw StateError('Local revision changed for $from');
      }
      if (_manifest.containsKey(to) || await _read(to, saveHash: false) != null) {
        throw StateError('File already exists: $to');
      }
      // If persistence fails after creation, leave both versions rather than
      // deleting the last copy of the note.
      await _writeNow(VaultDocument(
        path: to, bytes: document.bytes,
        modifiedAt: DateTime.now().toUtc(), etag: document.etag,
      ));
      await _deleteNow(from);
    }));
  }

  @override
  Future<void> delete(String path, {String? expectedEtag}) =>
      _serializeWrite(path, () => _deleteNow(path, expectedEtag: expectedEtag));

  Future<void> _deleteNow(String path, {String? expectedEtag}) async {
    if (!_isVaultObject(path)) {
      throw ArgumentError('Internal store key is not a vault file');
    }
    final current = _manifest[path];
    if (expectedEtag != null && current?.etag != expectedEtag) {
      throw StateError('Local revision changed for $path');
    }
    _manifest.remove(path);
    await _store.remove(path);
    await _manifestChanged();
    AppLog.debug('Cache', 'Удалён локальный объект $path');
  }

  Future<void> _saveManifest() async {
    final current = await _safeRead(_manifestKey);
    if (current != null && await _isValidManifest(current)) {
      await _store.write(_manifestBackupKey, current);
    }
    await _store.write(_manifestKey, await _encodeManifest());
    _manifestDirty = false;
  }

  @override
  Future<void> beginBatch() async {
    if (_batchDepth == 0) {
      await _store.write(
        _batchJournalKey,
        Uint8List.fromList(
          utf8.encode(
            jsonEncode({
              'formatVersion': 1,
              'startedAt': DateTime.now().toUtc().toIso8601String(),
            }),
          ),
        ),
      );
    }
    _batchDepth++;
    AppLog.debug('Cache', 'Начат пакет изменений, глубина $_batchDepth');
  }

  @override
  Future<void> endBatch() async {
    if (_batchDepth == 0) return;
    _batchDepth--;
    if (_batchDepth == 0 && _manifestDirty) await _saveManifest();
    if (_batchDepth == 0) await _store.remove(_batchJournalKey);
    AppLog.debug('Cache', 'Завершён пакет изменений, глубина $_batchDepth');
  }

  Future<void> _manifestChanged() async {
    _manifestDirty = true;
    if (_batchDepth == 0) await _saveManifest();
  }

  Future<_LoadedManifest> _loadManifest() async {
    final primary = await _safeRead(_manifestKey);
    if (primary != null) {
      try {
        return await _decodeManifest(primary);
      } catch (error) {
        AppLog.warning('Cache', 'Основной manifest повреждён: $error');
      }
    }
    final backup = await _safeRead(_manifestBackupKey);
    if (backup != null) {
      try {
        final decoded = await _decodeManifest(backup);
        AppLog.warning('Cache', 'Manifest восстановлен из резервной копии');
        return decoded.copyWith(recoveredFromBackup: true);
      } catch (error) {
        AppLog.warning('Cache', 'Резервный manifest повреждён: $error');
      }
    }
    AppLog.warning(
      'Cache',
      'Manifest отсутствует; выполняется сканирование кеша',
    );
    return const _LoadedManifest({}, legacy: true);
  }

  Future<_LoadedManifest> _decodeManifest(Uint8List bytes) async {
    final decoded = Map<String, Object?>.from(
      jsonDecode(utf8.decode(bytes)) as Map,
    );
    final version = decoded['formatVersion'];
    if (version == null) {
      return _LoadedManifest(_parseEntries(decoded), legacy: true);
    }
    if (version != _formatVersion) {
      throw FormatException('Неподдерживаемая версия manifest: $version');
    }
    final rawEntries = Map<String, Object?>.from(decoded['entries']! as Map);
    final expected = decoded['checksum']?.toString();
    final actual = await _entriesChecksum(rawEntries);
    if (expected == null || expected != actual) {
      throw const FormatException('Checksum manifest не совпадает');
    }
    return _LoadedManifest(_parseEntries(rawEntries));
  }

  Map<String, _ManifestItem> _parseEntries(Map<String, Object?> entries) => {
    for (final entry in entries.entries)
      entry.key: _ManifestItem.fromJson(
        Map<String, Object?>.from(entry.value! as Map),
      ),
  };

  Future<Uint8List> _encodeManifest() async {
    final entries = _orderedEntriesJson();
    return Uint8List.fromList(
      utf8.encode(
        jsonEncode({
          'formatVersion': _formatVersion,
          'generatedAt': DateTime.now().toUtc().toIso8601String(),
          'checksum': await _entriesChecksum(entries),
          'entries': entries,
        }),
      ),
    );
  }

  Map<String, Object?> _orderedEntriesJson() {
    final paths = _manifest.keys.toList()..sort();
    return {for (final path in paths) path: _manifest[path]!.toJson()};
  }

  Future<String> _entriesChecksum(Map<String, Object?> entries) async {
    final paths = entries.keys.toList()..sort();
    final canonical = jsonEncode({
      for (final path in paths) path: entries[path],
    });
    return base64UrlEncode((await _sha256.hash(utf8.encode(canonical))).bytes);
  }

  Future<bool> _isValidManifest(Uint8List bytes) async {
    try {
      await _decodeManifest(bytes);
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<Uint8List?> _safeRead(String key) async {
    try {
      return await _store.read(key);
    } catch (error) {
      AppLog.warning('Cache', 'Не удалось прочитать $key: $error');
      return null;
    }
  }

  Future<bool> _reconcileWithStoredObjects() async {
    final storedKeys = await _store.keys();
    final vaultKeys = storedKeys.where(_isVaultObject).toSet();
    var changed = false;

    for (final path in [..._manifest.keys]) {
      if (!_isVaultObject(path) ||
          (!_manifest[path]!.remoteOnly && !vaultKeys.contains(path))) {
        _manifest.remove(path);
        changed = true;
      }
    }

    for (final path in vaultKeys) {
      try {
        final bytes = await _store.read(path);
        if (bytes == null) continue;
        final hash = base64UrlEncode((await _sha256.hash(bytes)).bytes);
        final current = _manifest[path];
        if (current == null) {
          _manifest[path] = _ManifestItem(
            (await _store.lastModified(path))?.toUtc() ??
                DateTime.now().toUtc(),
            null,
            hash,
            bytesLength: bytes.length,
          );
          changed = true;
          AppLog.warning('Cache', 'В manifest возвращён объект-сирота: $path');
        } else if (current.remoteOnly ||
            current.hash != hash ||
            current.size == null) {
          _manifest[path] = current.copyWith(hash: hash, size: bytes.length);
          changed = true;
          AppLog.warning(
            'Cache',
            'Обновлён hash восстановленного объекта: $path',
          );
        }
      } catch (error) {
        if (_manifest.remove(path) != null) changed = true;
        AppLog.warning('Cache', 'Повреждённый объект исключён: $path ($error)');
      }
    }
    return changed;
  }

  bool _isVaultObject(String key) => !isInternalVaultStoreKey(key);
}

class _LoadedManifest {
  const _LoadedManifest(
    this.entries, {
    this.recoveredFromBackup = false,
    this.legacy = false,
  });

  final Map<String, _ManifestItem> entries;
  final bool recoveredFromBackup;
  final bool legacy;

  _LoadedManifest copyWith({bool? recoveredFromBackup}) => _LoadedManifest(
    entries,
    recoveredFromBackup: recoveredFromBackup ?? this.recoveredFromBackup,
    legacy: legacy,
  );
}

class _ManifestItem {
  const _ManifestItem(
    this.modifiedAt,
    this.etag,
    this.hash, {
    int? bytesLength,
    this.remoteOnly = false,
  }) : size = bytesLength;
  final DateTime modifiedAt;
  final String? etag;
  final String? hash;
  final int? size;
  final bool remoteOnly;

  factory _ManifestItem.fromJson(Map<String, Object?> json) => _ManifestItem(
    DateTime.parse(json['modifiedAt']! as String),
    json['etag'] as String?,
    json['hash'] as String?,
    bytesLength: json['size'] as int?,
    remoteOnly: json['remoteOnly'] == true,
  );

  _ManifestItem copyWith({String? hash, int? size}) => _ManifestItem(
    modifiedAt,
    etag,
    hash ?? this.hash,
    bytesLength: size ?? this.size,
  );

  Map<String, Object?> toJson() => {
    'modifiedAt': modifiedAt.toUtc().toIso8601String(),
    'etag': etag,
    'hash': hash,
    'size': size,
    if (remoteOnly) 'remoteOnly': true,
  };
}
