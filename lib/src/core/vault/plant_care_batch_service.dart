import '../../app/sync_controller.dart';
import '../../app/vault_controller.dart';
import '../crypto/encrypted_object_store.dart';
import 'life_hub.dart';
import 'vault_models.dart';

class PlantBatchResult {
  const PlantBatchResult({
    required this.completed,
    required this.remaining,
    this.error,
  });
  final List<String> completed, remaining;
  final String? error;
}

/// Records only the care actions explicitly selected by the user. Each plant
/// has its own append-only event, so a partially saved batch is recoverable.
class PlantCareBatchService {
  PlantCareBatchService(this.vault, this.sync);
  final VaultController vault;
  final SyncController sync;

  bool _isCurrent(EncryptedObjectStore expectedStore) =>
      vault.ready && identical(vault.store, expectedStore);

  Future<void> _validate(ParsedNote note, EncryptedObjectStore expectedStore) async {
    if (!_isCurrent(expectedStore)) {
      throw StateError('Хранилище было переключено');
    }
    final current = await vault.read(note.document.path);
    if (!_isCurrent(expectedStore) ||
        current == null || current.remoteOnly || current.metadataOnly ||
        current.text != note.document.text) {
      throw StateError('Карточка растения изменилась. Обновите список.');
    }
  }

  Future<PlantBatchResult> record({
    required List<ParsedNote> plants,
    required String action,
    required DateTime at,
    required EncryptedObjectStore expectedStore,
    String comment = '',
    void Function(int completed, int total)? onProgress,
  }) async {
    final section = lifeSections.firstWhere((s) => s.key == 'plants');
    final selected = List<ParsedNote>.of(plants);
    final paths = selected.map((note) => note.document.path).toList();
    final now = DateTime.now();
    if (!_isCurrent(expectedStore) || selected.isEmpty ||
        paths.toSet().length != paths.length ||
        !selected.every(section.includes) || !section.actions.contains(action) ||
        at.isAfter(now)) {
      throw StateError('Проверьте выбранные растения, действие и дату.');
    }
    // Validate the entire selection before any event is written.
    for (final note in selected) {
      await _validate(note, expectedStore);
    }
    final completed = <String>[];
    for (var index = 0; index < selected.length; index++) {
      final note = selected[index];
      final path = '$actionJournalFolder/${lifeDay(at)}-plants-${lifeNewId(now)}-$index.md';
      final source = lifeMarkdown({
        'type': 'vault-action',
        'section': 'plants',
        'target_path': note.document.path,
        'target_title': lifeTitle(note),
        'action': action,
        'day': lifeDay(at),
        'occurred_at': lifeLocalTime(at),
        'created': now.toUtc().toIso8601String(),
        'comment': comment.trim(),
      }, action, comment.trim());
      try {
        await _validate(note, expectedStore);
        await sync.saveNewNoteQueued(path, source, expectedStore: expectedStore);
        completed.add(note.document.path);
      } catch (_) {
        // If a later indexing/queue error followed the actual write, do not
        // encourage a duplicate event. Check only the original workspace.
        if (_isCurrent(expectedStore)) {
          try {
            final saved = await vault.read(path);
            if (_isCurrent(expectedStore) && saved?.text == source) {
              completed.add(note.document.path);
            }
          } catch (_) {
            // The caller must retain the unsaved selection.
          }
        }
        return PlantBatchResult(
          completed: List.unmodifiable(completed),
          remaining: List.unmodifiable(paths.where((p) => !completed.contains(p))),
          error: 'Запись прервана. Проверьте оставшиеся растения перед повтором.',
        );
      }
      onProgress?.call(completed.length, selected.length);
    }
    return PlantBatchResult(completed: List.unmodifiable(completed), remaining: const []);
  }
}
