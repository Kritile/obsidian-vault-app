import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:pavel_vault/src/app/vault_controller.dart';
import 'package:pavel_vault/src/core/crypto/encrypted_object_store.dart';

Future<VaultController> sample() async {
  final root = await Directory.systemTemp.createTemp('vellum-cache-clear-');
  addTearDown(()=>root.delete(recursive:true));
  final vault = VaultController();
  await vault.initializeStoreForTesting(EncryptedObjectStore(rootDirectory:root));
  return vault;
}

Future<void> syncBaseline(VaultController vault) async {
  final document = (await vault.read('Note.md'))!;
  await vault.store.write('__sync_state__', Uint8List.fromList(utf8.encode(jsonEncode({
    'Note.md': {'hash': document.contentHash},
  }))));
}

void main() {
  test('an unsynchronized note blocks cache deletion', () async {
    final vault = await sample();
    await vault.saveLocal('Note.md', 'Unsynced local data');
    await expectLater(vault.clearCurrent(imageCacheLimitBytes:1024), throwsStateError);
    expect((await vault.read('Note.md'))?.text,'Unsynced local data');
  });

  test('a note edited after known sync baseline blocks cache deletion', () async {
    final vault = await sample();
    await vault.saveLocal('Note.md', 'Synced');
    await syncBaseline(vault);
    await vault.saveLocal('Note.md', 'New offline edit');
    await expectLater(vault.clearCurrent(imageCacheLimitBytes:1024), throwsStateError);
    expect((await vault.read('Note.md'))?.text,'New offline edit');
  });

  test('an encrypted editor draft blocks cache deletion even when saved note is synced', () async {
    final vault = await sample();
    await vault.saveLocal('Note.md', 'Synced');
    await syncBaseline(vault);
    await vault.store.write('__draft_v1__:Note.md',Uint8List.fromList(utf8.encode('private draft')));
    await expectLater(vault.clearCurrent(imageCacheLimitBytes:1024), throwsStateError);
    expect(await vault.store.read('__draft_v1__:Note.md'),isNotNull);
  });

  test('pending remote operation blocks cache deletion', () async {
    final vault = await sample();
    await vault.saveLocal('Note.md', 'Synced');
    await syncBaseline(vault);
    await vault.store.write('__sync_outbox_v1__', Uint8List.fromList(utf8.encode('[{"path":"Note.md"}]')));
    await expectLater(vault.clearCurrent(imageCacheLimitBytes:1024), throwsStateError);
    expect(await vault.store.read('__sync_outbox_v1__'),isNotNull);
  });

  test('verified clean cache can be cleared while local preferences survive', () async {
    final vault = await sample();
    await vault.saveLocal('Note.md', 'Synced');
    await syncBaseline(vault);
    await vault.store.write('__vellum_workspace_pins_v1__',Uint8List.fromList(utf8.encode('[]')));
    await vault.clearCurrent(imageCacheLimitBytes:1024);
    expect(await vault.read('Note.md'),isNull);
    expect(await vault.store.read('__vellum_workspace_pins_v1__'),isNotNull);
  });
}
