import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:pavel_vault/src/app/vault_controller.dart';
import 'package:pavel_vault/src/core/crypto/encrypted_object_store.dart';

void main() {
  test('renaming a note rewrites actual links but not literal code examples', () async {
    final directory = await Directory.systemTemp.createTemp('vellum-move-literal-');
    addTearDown(() => directory.delete(recursive: true));
    final vault = VaultController();
    await vault.initializeStoreForTesting(EncryptedObjectStore(rootDirectory: directory));
    await vault.saveLocal('Areas/Old.md', '# Old');
    const source = '[[Old]]\n\n`[[Old]]`\n\n```text\n[[Old]]\n[old](Old.md)\n```\n\n[old](Old.md)\n\n~~~text\n[[Old]]';
    await vault.saveLocal('Areas/Source.md', source);
    await vault.moveNote('Areas/Old.md', 'Areas/New.md');
    const expected = '[[Areas/New]]\n\n`[[Old]]`\n\n```text\n[[Old]]\n[old](Old.md)\n```\n\n[old](Areas/New.md)\n\n~~~text\n[[Old]]';
    expect((await vault.read('Areas/Source.md'))?.text, expected);
    expect(await vault.read('Areas/Old.md'), isNull);
    expect((await vault.read('Areas/New.md'))?.text, '# Old');
  });
}
