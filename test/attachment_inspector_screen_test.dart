import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pavel_vault/src/app/providers.dart';
import 'package:pavel_vault/src/app/vault_controller.dart';
import 'package:pavel_vault/src/core/crypto/encrypted_object_store.dart';
import 'package:pavel_vault/src/core/vault/vault_models.dart';
import 'package:pavel_vault/src/features/vault/vault_browser_screen.dart';

class _LocalVault extends VaultController {
  final reads=<String>[];
  final reply=Completer<VaultDocument?>();
  @override
  Future<VaultDocument?> read(String path) {
    reads.add(path);
    return reply.future;
  }
  void changedWorkspace(){store=EncryptedObjectStore();notifyListeners();}
}

void main(){
  testWidgets('local file opens a bounded explicit preview without automatic reading or network', (tester) async {
    final vault=_LocalVault()..ready=true..store=EncryptedObjectStore();
    final file=VaultDocument(path:'Files/readme.txt',bytes:vault.parser.encode('Локальный текст'),modifiedAt:DateTime(2026,12,24));
    vault.index.rebuild([file]);
    await tester.binding.setSurfaceSize(const Size(240,800));
    addTearDown(()=>tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(ProviderScope(overrides:[
      vaultControllerProvider.overrideWith((ref)=>vault),
    ],child:const MaterialApp(home:Scaffold(body:VaultBrowserScreen()))));
    await tester.pumpAndSettle();
    await tester.tap(find.text('readme.txt'));await tester.pumpAndSettle();
    expect(find.text('Сведения о файле'),findsOneWidget);
    expect(vault.reads,isEmpty);
    await tester.tap(find.text('Предпросмотр'));await tester.pump();
    expect(vault.reads,['Files/readme.txt']);
    vault.reply.complete(file);
    await tester.pumpAndSettle();
    expect(find.text('Локальный текст'),findsOneWidget);
    vault.changedWorkspace();await tester.pumpAndSettle();
    expect(find.text('Локальный текст'),findsNothing);
    expect(find.textContaining('Хранилище изменилось'),findsOneWidget);
    expect(tester.takeException(),isNull);
  });

  testWidgets('preview completion cannot leak old profile content after switching workspace', (tester) async {
    final vault=_LocalVault()..ready=true..store=EncryptedObjectStore();
    final file=VaultDocument(path:'Files/a.txt',bytes:vault.parser.encode('Старое содержимое'),modifiedAt:DateTime(2026));
    vault.index.rebuild([file]);
    await tester.pumpWidget(ProviderScope(overrides:[
      vaultControllerProvider.overrideWith((ref)=>vault),
    ],child:const MaterialApp(home:Scaffold(body:VaultBrowserScreen()))));
    await tester.pumpAndSettle();
    await tester.tap(find.text('a.txt'));await tester.pumpAndSettle();
    await tester.tap(find.text('Предпросмотр'));await tester.pump();
    vault.changedWorkspace();vault.reply.complete(file);
    await tester.pumpAndSettle();
    expect(find.text('Старое содержимое'),findsNothing);
    expect(find.textContaining('Хранилище изменилось'),findsOneWidget);
    expect(tester.takeException(),isNull);
  });
}
