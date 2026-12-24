import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:pavel_vault/src/core/crypto/encrypted_object_store.dart';
import 'package:pavel_vault/src/core/vault/encrypted_cached_repository.dart';
import 'package:pavel_vault/src/core/vault/vault_models.dart';

VaultDocument doc(String content) => VaultDocument(path:'note.md',
  bytes:Uint8List.fromList(utf8.encode(content)),modifiedAt:DateTime.now());

void main() {
  test('encrypted conditional write waits for a concurrent local edit, then refuses stale replacement', () async {
    final root=await Directory.systemTemp.createTemp('vellum-cas-');
    addTearDown(()=>root.delete(recursive:true));
    final entered=Completer<void>();
    final gate=Completer<void>();
    var block=false, blocked=false;
    final store=EncryptedObjectStore(rootDirectory:root,beforeAtomicRename:(temporary,target) async {
      if(block && !blocked) {
        blocked=true;
        entered.complete();
        await gate.future;
      }
    });
    final repo=EncryptedCachedRepository(store);
    await repo.initialize();
    await repo.write(doc('old'));
    final old=(await repo.read('note.md'))!.contentHash!;
    block=true;
    final write=repo.write(doc('newer'));
    await entered.future;
    final conditional=repo.replaceIfUnchanged(doc('stale resolution'),old);
    gate.complete();
    await write;
    expect(await conditional,isFalse);
    expect((await repo.read('note.md'))!.text,'newer');
    expect(await repo.deleteIfUnchanged('note.md',old),isFalse);
    final current=(await repo.read('note.md'))!.contentHash!;
    expect(await repo.replaceIfUnchanged(doc('accepted'),current),isTrue);
    expect((await repo.read('note.md'))!.text,'accepted');
    final accepted=(await repo.read('note.md'))!.contentHash!;
    expect(await repo.deleteIfUnchanged('note.md',accepted),isTrue);
    expect(await repo.read('note.md'),isNull);
  });
}
