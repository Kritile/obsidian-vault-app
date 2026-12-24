import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:pavel_vault/src/app/vault_controller.dart';
import 'package:pavel_vault/src/core/crypto/encrypted_object_store.dart';
import 'package:pavel_vault/src/core/vault/encrypted_cached_repository.dart';
import 'package:pavel_vault/src/core/vault/vault_models.dart';

VaultDocument doc(String path, String source) => VaultDocument(
  path: path, bytes: Uint8List.fromList(utf8.encode(source)),
  modifiedAt: DateTime.utc(2026, 12, 24),
);

void main() {
  test('repository move never overwrites an existing destination', () async {
    final store = _MemoryStore();
    final repository = EncryptedCachedRepository(store);
    await repository.initialize();
    await repository.write(doc('Old.md', 'original'));
    await repository.write(doc('New.md', 'destination'));
    await expectLater(repository.move('Old.md', 'New.md'), throwsStateError);
    expect((await repository.read('Old.md'))?.text, 'original');
    expect((await repository.read('New.md'))?.text, 'destination');
  });

  test('move locks both paths so a simultaneous source edit is preserved', () async {
    final store = _MemoryStore();
    final repository = EncryptedCachedRepository(store);
    await repository.initialize();
    await repository.write(doc('Old.md', 'original'));
    store.gateDestination = true;
    final moving = repository.move('Old.md', 'New.md');
    await store.destinationStarted.future;
    final writing = repository.write(doc('Old.md', 'later edit'));
    await Future.any<void>([
      store.sourceEdited.future,
      Future<void>.delayed(const Duration(milliseconds: 25)),
    ]);
    store.destinationGate.complete();
    await moving;
    await writing;
    expect((await repository.read('New.md'))?.text, 'original');
    expect((await repository.read('Old.md'))?.text, 'later edit');
  });

  test('remote-only destination metadata is never overwritten by a local move', () async {
    final repository = EncryptedCachedRepository(_MemoryStore());
    await repository.initialize();
    await repository.write(doc('Old.md', 'original'));
    await repository.rememberRemoteOnly(const VaultFileMetadata(
      path: 'New.md', contentHash: 'server-hash', size: 12, remoteOnly: true,
    ));
    await expectLater(repository.move('Old.md', 'New.md'), throwsStateError);
    expect((await repository.read('Old.md'))?.text, 'original');
    expect((await repository.listMetadata()).singleWhere((m)=>m.path=='New.md').remoteOnly, isTrue);
  });

  test('moving a note rewrites latest backlinks without dropping edits absent from index', () async {
    final root = await Directory.systemTemp.createTemp('vellum-move-latest-');
    addTearDown(()=>root.delete(recursive:true));
    final vault = VaultController();
    await vault.initializeStoreForTesting(EncryptedObjectStore(rootDirectory:root));
    await vault.saveLocal('Notes/Old.md', '# Old');
    await vault.saveLocal('Notes/Reference.md', '[[Old]]');
    await vault.cache.write(doc('Notes/Reference.md', '[[Old]]\n\nConcurrent new paragraph'));
    await vault.moveNote('Notes/Old.md', 'Notes/New.md');
    expect((await vault.read('Notes/Reference.md'))?.text, '[[Notes/New]]\n\nConcurrent new paragraph');
  });
}

class _MemoryStore extends EncryptedObjectStore {
  final values = <String, Uint8List>{};
  bool gateDestination = false;
  final destinationStarted = Completer<void>();
  final destinationGate = Completer<void>();
  final sourceEdited = Completer<void>();
  @override
  Future<void> initialize() async {}
  @override
  Future<Uint8List?> read(String key) async => values[key];
  @override
  Future<void> write(String key, Uint8List clearBytes) async {
    if (gateDestination && key == 'New.md') {
      destinationStarted.complete();
      await destinationGate.future;
    }
    values[key] = Uint8List.fromList(clearBytes);
    if (key == 'Old.md' && utf8.decode(clearBytes) == 'later edit') {
      sourceEdited.complete();
    }
  }
  @override
  Future<void> remove(String key) async { values.remove(key); }
  @override
  Future<Set<String>> keys() async => values.keys.toSet();
  @override
  Future<DateTime?> lastModified(String key) async => DateTime.utc(2026, 12, 24);
}
