import 'dart:convert';

import 'package:cryptography/cryptography.dart';

import '../crypto/encrypted_object_store.dart';
import 'encrypted_cached_repository.dart';
import 'vault_repository.dart';

/// Determine whether each real cached object is exactly the last verified
/// server revision. Unknown/corrupted state, drafts, and pending operations
/// fail closed. No payloads or private filenames are included in errors.
Future<Map<String, String>> verifiedDisposableRevisions(
  EncryptedObjectStore store,
  EncryptedCachedRepository repository,
) async {
  final keys = await store.keys();
  if (keys.any((key) => key.startsWith('__draft_v1__:'))) {
    throw StateError('Есть несохранённые черновики. Восстановите или удалите их перед очисткой.');
  }
  final outbox = await store.read('__sync_outbox_v1__');
  if (outbox != null) {
    try {
      final entries = jsonDecode(utf8.decode(outbox));
      if (entries is! List || entries.isNotEmpty) {
        throw StateError('Есть незавершённые операции синхронизации.');
      }
    } on FormatException {
      throw StateError('Не удалось проверить очередь синхронизации.');
    }
  }
  final files = keys.where((key) => !isInternalVaultStoreKey(key)).toSet();
  if (files.isEmpty) return {};
  final rawState = await store.read('__sync_state__');
  Map<String, Object?> state;
  try {
    if (rawState == null) throw const FormatException();
    state = Map<String, Object?>.from(jsonDecode(utf8.decode(rawState)) as Map);
  } catch (_) {
    throw StateError('Нет проверенной истории синхронизации. Очистка отменена.');
  }
  final catalogue = {for (final item in await repository.listMetadata()) item.path: item};
  final hashes = <String, String>{};
  final sha = Sha256();
  for (final path in files) {
    final metadata = catalogue[path];
    final record = state[path];
    final expected = record is Map ? record['hash'] : null;
    final bytes = await store.read(path);
    if (metadata == null || metadata.remoteOnly || bytes == null || expected is! String) {
      throw StateError('Есть локальные данные без подтверждённой серверной версии.');
    }
    final actual = base64UrlEncode((await sha.hash(bytes)).bytes);
    if (actual != expected) {
      throw StateError('Есть несинхронизированные локальные изменения.');
    }
    hashes[path] = actual;
  }
  return hashes;
}

Future<void> removeVerifiedCachePayloads(
  EncryptedCachedRepository repository, Map<String, String> revisions,
) async {
  await repository.beginBatch();
  try {
    for (final entry in revisions.entries) {
      if (!await repository.deleteIfUnchanged(entry.key, entry.value)) {
        throw StateError('Локальные данные изменились во время очистки. Новая версия сохранена.');
      }
    }
  } finally {
    await repository.endBatch();
  }
}
