import 'dart:async';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pavel_vault/src/app/providers.dart';
import 'package:pavel_vault/src/app/vault_controller.dart';
import 'package:pavel_vault/src/core/crypto/encrypted_object_store.dart';
import 'package:pavel_vault/src/core/vault/vault_models.dart';
import 'package:pavel_vault/src/features/vault/vault_browser_screen.dart';
import 'package:pavel_vault/src/features/vault/attachment_inspector_screen.dart';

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
  testWidgets('a stale card cannot open metadata or preview in a replacement store',(tester)async{
    final oldStore=EncryptedObjectStore(),vault=_LocalVault()..ready=true..store=EncryptedObjectStore();
    final file=VaultDocument(path:'Files/old.pdf',bytes:Uint8List.fromList([1,2]),modifiedAt:DateTime(2026));
    await tester.pumpWidget(ProviderScope(overrides:[
      vaultControllerProvider.overrideWith((ref)=>vault),
    ],child:MaterialApp(home:AttachmentInspectorScreen(file:file,expectedStore:oldStore))));
    await tester.pumpAndSettle();
    expect(find.textContaining('Хранилище изменилось'),findsOneWidget);
    expect(find.text('Files/old.pdf'),findsNothing);
    expect(vault.reads,isEmpty);
    expect(tester.takeException(),isNull);
  });

  testWidgets('approved copy passes exact local bytes to the chosen destination',(tester)async{
    final vault=_LocalVault()..ready=true..store=EncryptedObjectStore();
    final bytes=Uint8List.fromList([0,1,2,255]);
    final file=VaultDocument(path:'Files/manual.pdf',bytes:bytes,modifiedAt:DateTime(2026));
    String? name;Uint8List? copied;
    await tester.pumpWidget(ProviderScope(overrides:[
      vaultControllerProvider.overrideWith((ref)=>vault),
    ],child:MaterialApp(home:AttachmentInspectorScreen(file:file,saveCopy:(n,b)async{name=n;copied=b;return 'selected-location';}))));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Сохранить копию'));await tester.pump();
    await tester.pump(const Duration(milliseconds:300));
    await tester.tap(find.widgetWithText(FilledButton,'Сохранить'));await tester.pump();
    expect(vault.reads,['Files/manual.pdf']);
    expect(copied,isNull);
    vault.reply.complete(file);await tester.pumpAndSettle();
    expect(name,'manual.pdf');expect(copied,orderedEquals(bytes));
    expect(find.text('Копия сохранена'),findsOneWidget);
    expect(tester.takeException(),isNull);
  });
  testWidgets('copy read completed after profile change never reaches destination picker',(tester)async{
    final vault=_LocalVault()..ready=true..store=EncryptedObjectStore();
    final file=VaultDocument(path:'Files/manual.pdf',bytes:Uint8List.fromList([1,2,3]),modifiedAt:DateTime(2026));
    var copies=0;
    await tester.pumpWidget(ProviderScope(overrides:[
      vaultControllerProvider.overrideWith((ref)=>vault),
    ],child:MaterialApp(home:AttachmentInspectorScreen(file:file,saveCopy:(_,_)async{copies++;return 'selected-location';}))));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Сохранить копию'));await tester.pump();
    await tester.pump(const Duration(milliseconds:300));
    await tester.tap(find.widgetWithText(FilledButton,'Сохранить'));await tester.pump();
    vault.changedWorkspace();vault.reply.complete(file);await tester.pumpAndSettle();
    expect(copies,0);
    expect(find.textContaining('Хранилище изменилось'),findsOneWidget);
    expect(tester.takeException(),isNull);
  });

  testWidgets('export requires explicit plaintext copy confirmation before reading the file',(tester)async{
    final vault=_LocalVault()..ready=true..store=EncryptedObjectStore();
    final file=VaultDocument(path:'Files/manual.pdf',bytes:Uint8List.fromList([1,2,3]),modifiedAt:DateTime(2026));
    await tester.binding.setSurfaceSize(const Size(240,800));
    addTearDown(()=>tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(ProviderScope(overrides:[
      vaultControllerProvider.overrideWith((ref)=>vault),
    ],child:MaterialApp(home:AttachmentInspectorScreen(file:file))));
    await tester.pumpAndSettle();
    expect(vault.reads,isEmpty);
    await tester.tap(find.text('Сохранить копию'));await tester.pumpAndSettle();
    expect(find.textContaining('незашифрованную копию'),findsOneWidget);
    expect(vault.reads,isEmpty);
    await tester.tap(find.text('Отмена'));await tester.pumpAndSettle();
    expect(vault.reads,isEmpty);
    expect(tester.takeException(),isNull);
  });

  testWidgets('large text attachment shows size limit and cannot be read automatically',(tester)async{
    final vault=_LocalVault()..ready=true..store=EncryptedObjectStore();
    final file=VaultDocument(path:'Files/large.txt',bytes:Uint8List(128*1024+1),modifiedAt:DateTime(2026));
    await tester.pumpWidget(ProviderScope(overrides:[
      vaultControllerProvider.overrideWith((ref)=>vault),
    ],child:MaterialApp(home:AttachmentInspectorScreen(file:file))));
    await tester.pumpAndSettle();
    expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton,'Предпросмотр')).onPressed,isNull);
    expect(find.textContaining('Лимит предпросмотра'),findsOneWidget);
    expect(vault.reads,isEmpty);
    expect(tester.takeException(),isNull);
  });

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
