import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:pavel_vault/src/app/sync_controller.dart';
import 'package:pavel_vault/src/app/vault_controller.dart';
import 'package:pavel_vault/src/core/crypto/encrypted_object_store.dart';
import 'package:pavel_vault/src/core/vault/vault_models.dart';

void main() {
  test('exclusive note creation refuses a path that appeared since planning', () async {
    final root=await Directory.systemTemp.createTemp('vellum-create-cas-');
    addTearDown(()=>root.delete(recursive:true));
    final vault=VaultController();
    await vault.initializeStoreForTesting(EncryptedObjectStore(rootDirectory:root));
    final sync=SyncController(vault);sync.configure(null);addTearDown(sync.dispose);
    final hash=await sync.saveNewNoteIfAbsent('New.md','first',expectedStore:vault.store);
    expect(hash,(await vault.read('New.md'))?.contentHash);
    await expectLater(sync.saveNewNoteIfAbsent('New.md','different',expectedStore:vault.store),
      throwsA(isA<NoteRevisionChanged>()));
    expect((await vault.read('New.md'))?.text,'first');
  });

  test('optimistic editor save refuses newer local revision without overwriting it', () async {
    final root=await Directory.systemTemp.createTemp('vellum-editor-cas-');
    addTearDown(()=>root.delete(recursive:true));
    final vault=VaultController();
    await vault.initializeStoreForTesting(EncryptedObjectStore(rootDirectory:root));
    final sync=SyncController(vault);
    sync.configure(null);
    addTearDown(sync.dispose);
    await vault.saveLocal('Note.md','# Original');
    final original=(await vault.read('Note.md'))!;
    final store=vault.store;
    await vault.saveLocal('Note.md','# New server download');
    await expectLater(sync.saveEditedNote('Note.md','# Stale draft',expectedHash:original.contentHash!,expectedStore:store),
      throwsA(isA<NoteRevisionChanged>()));
    expect((await vault.read('Note.md'))?.text,'# New server download');
  });

  test('matching editor revision saves and returns exact new hash, but another workspace cannot receive it', () async {
    final root=await Directory.systemTemp.createTemp('vellum-editor-origin-');
    addTearDown(()=>root.delete(recursive:true));
    final vault=VaultController();
    await vault.initializeStoreForTesting(EncryptedObjectStore(rootDirectory:Directory('${root.path}/first')));
    final sync=SyncController(vault);sync.configure(null);addTearDown(sync.dispose);
    await vault.saveLocal('Note.md','# Original');
    final original=(await vault.read('Note.md'))!;
    final store=vault.store;
    final hash=await sync.saveEditedNote('Note.md','# Edited',expectedHash:original.contentHash!,expectedStore:store);
    expect((await vault.read('Note.md'))?.text,'# Edited');
    expect(hash,(await vault.read('Note.md'))?.contentHash);
    expect(hash,isNot(original.contentHash));
    await vault.initializeStoreForTesting(EncryptedObjectStore(rootDirectory:Directory('${root.path}/second')));
    await vault.saveLocal('Note.md','# Second profile');
    await expectLater(sync.saveEditedNote('Note.md','# Wrong',expectedHash:hash,expectedStore:store),throwsA(isA<StateError>()));
    expect((await vault.read('Note.md'))?.text,'# Second profile');
  });
}
