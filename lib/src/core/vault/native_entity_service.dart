import '../../app/sync_controller.dart';
import '../../app/vault_controller.dart';
import '../crypto/encrypted_object_store.dart';
import 'native_entity.dart';
import 'vault_creation_support.dart';
import 'vault_models.dart';

final class NativeEntityService extends VaultCreationService {
  NativeEntityService(VaultController vault, this.sync) : super(vault, sync.saveNote);
  final SyncController sync;

  Future<String> create(
    NativeEntityKind kind,
    Map<String, Object?> values, {
    EncryptedObjectStore? expectedStore,
  }) async {
    if (!vault.ready) throw StateError('Хранилище не открыто');
    final store = expectedStore ?? vault.store;
    final definition = nativeEntityDefinitions.firstWhere((item) => item.kind == kind);
    final title = values['title']?.toString().trim();
    if (title == null || title.isEmpty) throw ArgumentError('Название обязательно');
    final source = NativeEntityTemplate().build(kind, Map.of(values));
    final name = safeFileName(title);
    for (var index=1; index<=1000; index++) {
      if (!identical(vault.store, store)) throw StateError('Хранилище было переключено');
      final path = index == 1 ? '${definition.folder}/$name.md' : '${definition.folder}/$name-$index.md';
      if (await vault.read(path) != null) continue;
      if (!identical(vault.store, store)) throw StateError('Хранилище было переключено');
      try {
        await sync.saveNewNoteQueued(path, source, expectedStore: store);
        return path;
      } on NoteRevisionChanged {
        // A competing record owns this filename, try the next suffix.
      }
    }
    throw StateError('Не удалось подобрать свободное имя записи');
  }
}
