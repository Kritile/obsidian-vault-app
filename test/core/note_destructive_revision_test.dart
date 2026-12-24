import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:pavel_vault/src/app/sync_controller.dart';
import 'package:pavel_vault/src/app/vault_controller.dart';
import 'package:pavel_vault/src/core/crypto/encrypted_object_store.dart';
import 'package:pavel_vault/src/core/vault/vault_models.dart';

void main() {
  test('stale explicit delete never deletes the newer note', () async {
    final root=await Directory.systemTemp.createTemp('vellum-delete-revision-');
    addTearDown(()=>root.delete(recursive:true));
    final vault=VaultController();
    await vault.initializeStoreForTesting(EncryptedObjectStore(rootDirectory:root));
    final sync=SyncController(vault);sync.configure(null);addTearDown(sync.dispose);
    await vault.saveLocal('Note.md','Original');
    final hash=(await vault.read('Note.md'))!.contentHash!;
    await vault.saveLocal('Note.md','New revision');
    await expectLater(sync.deleteEditedNote('Note.md',expectedHash:hash,expectedStore:vault.store),throwsA(anyOf(isA<StateError>(),isA<NoteRevisionChanged>())));
    expect((await vault.read('Note.md'))?.text,'New revision');
  });

  test('stale explicit move never relocates a newer note', () async {
    final root=await Directory.systemTemp.createTemp('vellum-move-revision-');
    addTearDown(()=>root.delete(recursive:true));
    final vault=VaultController();
    await vault.initializeStoreForTesting(EncryptedObjectStore(rootDirectory:root));
    final sync=SyncController(vault);sync.configure(null);addTearDown(sync.dispose);
    await vault.saveLocal('Note.md','Original');
    final hash=(await vault.read('Note.md'))!.contentHash!;
    await vault.saveLocal('Note.md','New revision');
    await expectLater(sync.moveEditedNote('Note.md','Moved.md',expectedHash:hash,expectedStore:vault.store),throwsA(anyOf(isA<StateError>(),isA<NoteRevisionChanged>())));
    expect((await vault.read('Note.md'))?.text,'New revision');
    expect(await vault.read('Moved.md'),isNull);
  });
}
