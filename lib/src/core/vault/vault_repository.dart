import 'vault_models.dart';

abstract interface class VaultRepository {
  Future<List<VaultDocument>> list();
  Future<VaultDocument?> read(String path);
  Future<void> write(VaultDocument document, {String? expectedEtag});
  Future<void> move(String from, String to, {String? expectedEtag});
  Future<void> delete(String path, {String? expectedEtag});
}

abstract interface class BatchableVaultRepository {
  Future<void> beginBatch();
  Future<void> endBatch();
}

/// Optional fast listing of the encrypted cache without decrypting payloads.
abstract interface class MetadataVaultRepository {
  Future<List<VaultFileMetadata>> listMetadata();
}

/// Internal Life Log settings must never be treated as vault documents.
bool isLifeLogStoreKey(String key) =>
    key == '__vellum_life_log_settings_v1__' ||
    key == '__vellum_life_device_v1__';
