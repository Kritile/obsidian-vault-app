import 'vault_models.dart';

abstract interface class VaultRepository {
  Future<List<VaultDocument>> list();
  Future<VaultDocument?> read(String path);
  Future<void> write(VaultDocument document, {String? expectedEtag});
  Future<void> move(String from, String to, {String? expectedEtag});
  Future<void> delete(String path, {String? expectedEtag});
}

/// Optional per-path compare-and-set capability used to avoid replacing
/// newer local edits during conflict resolution. A null hash means absent.
abstract interface class ConditionalVaultRepository {
  Future<bool> replaceIfUnchanged(VaultDocument document, String? expectedContentHash);
  Future<bool> deleteIfUnchanged(String path, String? expectedContentHash);
}

abstract interface class BatchableVaultRepository {
  Future<void> beginBatch();
  Future<void> endBatch();
}

/// Optional fast listing of the encrypted cache without decrypting payloads.
abstract interface class MetadataVaultRepository {
  Future<List<VaultFileMetadata>> listMetadata();
}

/// Optional capability for cataloguing server attachments without local bytes.
abstract interface class RemoteCatalogueVaultRepository {
  /// Only records metadata when no real local file exists. Returns false if
  /// local content must be preserved and handled by ordinary reconciliation.
  Future<bool> rememberRemoteOnly(VaultFileMetadata metadata);

  /// Forgets a catalogue-only entry, never deletes real local content.
  Future<void> forgetRemoteOnly(String path);

  /// Materializes a deferred attachment without replacing a new local edit.
  Future<bool> hydrateIfMissing(VaultDocument document);
}

const syncOutboxQuarantinePrefix='__sync_outbox_quarantine_v1__:';

/// Encrypted local store records are not user vault documents. Reserve only
/// explicit keys/namespaces; a legitimate Markdown path starting with '__'
/// (including a similarly named note) remains a vault file.
bool isInternalVaultStoreKey(String key) {
  const keys = <String>{
    '__manifest__',
    '__manifest_backup__',
    '__manifest_batch_v1__',
    '__sync_state__',
    '__sync_outbox_v1__',
    '__image_cache_manifest_v1__',
  };
  if (keys.contains(key) ||
      key.startsWith('__draft_v1__:') ||
      key.startsWith('__base__:') ||
      key.startsWith('__image__:')) {
    return true;
  }
  return isLocalVaultPreferenceKey(key);
}

/// Device-local state that should survive a vault content-cache refresh.
/// Watch receipts prevent replayed operations after recovery.
bool isLocalVaultPreferenceKey(String key) =>
    key == '__attachment_offline_policy_v1__' ||
    key == '__vellum_life_device_v1__' ||
    key == '__vellum_workspace_pins_v1__' ||
    key == '__vellum_workspace_recent_v1__' ||
    key == '__vellum_sync_history_v1__' ||
    (key.startsWith(syncOutboxQuarantinePrefix)&&!key.contains('/')&&!key.contains('.')) ||
    (!key.contains('/') &&
        !key.contains('.') &&
        (key.startsWith('__vellum_life_log_') ||
            key.startsWith('__vellum_watch_') ||
            key.startsWith('__vellum_health_')));
