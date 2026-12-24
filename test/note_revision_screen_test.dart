import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pavel_vault/src/app/providers.dart';
import 'package:pavel_vault/src/app/sync_controller.dart';
import 'package:pavel_vault/src/app/vault_controller.dart';
import 'package:pavel_vault/src/core/crypto/encrypted_object_store.dart';
import 'package:pavel_vault/src/core/vault/vault_models.dart';
import 'package:pavel_vault/src/features/vault/note_screen.dart';

class _DraftStore extends EncryptedObjectStore {
  final values = <String, Uint8List>{};
  @override
  Future<Uint8List?> read(String key) async => values[key];
  @override
  Future<void> write(String key, Uint8List clearBytes) async {
    values[key] = Uint8List.fromList(clearBytes);
  }
  @override
  Future<void> remove(String key) async { values.remove(key); }
}

class _RevisionSync extends SyncController {
  _RevisionSync(super.vault);
  int unguarded = 0;
  int guarded = 0;
  String? hash;
  EncryptedObjectStore? store;
  @override
  Future<void> saveNote(String path, String source) async { unguarded++; }
  @override
  Future<String> saveEditedNote(String path, String source, {
    required String expectedHash, required EncryptedObjectStore expectedStore,
  }) async {
    guarded++;
    hash = expectedHash;
    store = expectedStore;
    throw const NoteRevisionChanged();
  }
}

void main() {
  testWidgets('stale editor submit uses captured revision and leaves draft editable', (tester) async {
    final vault = VaultController()..ready = true;
    final store = _DraftStore();
    vault.store = store;
    final note = vault.parser.parse(VaultDocument(
      path: 'Note.md', bytes: vault.parser.encode('# Original'),
      modifiedAt: DateTime(2026), contentHash: 'original-hash',
    ));
    final sync = _RevisionSync(vault);
    await tester.pumpWidget(ProviderScope(overrides: [
      vaultControllerProvider.overrideWith((ref) => vault),
      syncControllerProvider.overrideWith((ref) => sync),
    ], child: MaterialApp(home: NoteScreen(note: note))));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.edit_outlined));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '# Unsaved draft');
    await tester.tap(find.byIcon(Icons.save_outlined));
    await tester.pumpAndSettle();
    expect(sync.unguarded, 0);
    expect(sync.guarded, 1);
    expect(sync.hash, 'original-hash');
    expect(sync.store, same(store));
    expect(find.text('# Unsaved draft'), findsOneWidget);
    expect(find.textContaining('Заметка изменилась'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  });

  testWidgets('stale checkbox uses captured revision rather than overwriting newer note', (tester) async {
    final vault = VaultController()..ready = true;
    final store = _DraftStore();
    vault.store = store;
    final note = vault.parser.parse(VaultDocument(
      path: 'Note.md', bytes: vault.parser.encode('# Original\n- [ ] Task'),
      modifiedAt: DateTime(2026), contentHash: 'original-hash',
    ));
    final sync = _RevisionSync(vault);
    await tester.pumpWidget(ProviderScope(overrides: [
      vaultControllerProvider.overrideWith((ref) => vault),
      syncControllerProvider.overrideWith((ref) => sync),
    ], child: MaterialApp(home: NoteScreen(note: note))));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(Checkbox));
    await tester.pumpAndSettle();
    expect(sync.unguarded, 0);
    expect(sync.guarded, 1);
    expect(sync.hash, 'original-hash');
    expect(tester.widget<Checkbox>(find.byType(Checkbox)).value, false);
    expect(find.textContaining('Заметка изменилась'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  });
}
