import 'dart:convert';

import 'package:cryptography/cryptography.dart';

import '../../app/sync_controller.dart';
import '../../app/vault_controller.dart';
import '../crypto/encrypted_object_store.dart';
import 'life_hub.dart';

typedef CareTarget = ({String path, String id});

/// A group action is still one factual event per explicitly chosen specimen.
/// Validate all targets before changing the journal, then save one revision.
class CareBatchService {
  CareBatchService(this.vault, this.sync);
  final VaultController vault;
  final SyncController sync;

  Future<int> record({
    required List<CareTarget> targets,
    required String action,
    required DateTime at,
    required EncryptedObjectStore expectedStore,
    String result = '',
    String comment = '',
  }) async {
    void requireWorkspace() {
      if (!vault.ready || !identical(vault.store, expectedStore)) {
        throw StateError('Хранилище было переключено');
      }
    }
    requireWorkspace();
    if (targets.isEmpty || !careActions.contains(action) ||
        at.isAfter(DateTime.now())) {
      throw StateError('Выберите особей, действие и фактическую дату');
    }
    final paths = <String>{}, ids = <String>{};
    final section = lifeSections.firstWhere((s) => s.key == 'arachnids');
    // Capture caller selection before asynchronous reads.
    final selected = List<CareTarget>.unmodifiable(targets);
    for (final target in selected) {
      if (target.id.trim().isEmpty || !paths.add(target.path) || !ids.add(target.id)) {
        throw StateError('Выбор содержит повторяющуюся или неопознанную особь');
      }
      final document = await vault.read(target.path);
      requireWorkspace();
      if (document == null) throw StateError('Карточка особи недоступна');
      final note = vault.parser.validate(document);
      if (!section.includes(note) || lifeText(note.frontmatter['id']) != target.id) {
        throw StateError('Карточка особи изменилась. Выберите её заново.');
      }
    }
    final old = await vault.read(careJournalPath);
    requireWorkspace();
    if (old == null) throw StateError('Журнал ухода ещё не синхронизирован');
    var source = old.text;
    for (final target in selected) {
      source = appendCareJournal(source, path: target.path, id: target.id,
          action: action, at: at, result: result, comment: comment);
    }
    final hash = old.contentHash ?? base64UrlEncode((await Sha256().hash(old.bytes)).bytes);
    requireWorkspace();
    await sync.saveEditedNoteQueued(careJournalPath, source, expectedHash: hash, expectedStore: expectedStore);
    return selected.length;
  }
}
