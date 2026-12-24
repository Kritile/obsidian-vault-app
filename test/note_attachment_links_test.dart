import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pavel_vault/src/app/providers.dart';
import 'package:pavel_vault/src/app/vault_controller.dart';
import 'package:pavel_vault/src/core/crypto/encrypted_object_store.dart';
import 'package:pavel_vault/src/core/vault/vault_models.dart';
import 'package:pavel_vault/src/features/vault/note_screen.dart';

class _DraftStore extends EncryptedObjectStore {
  @override Future<Uint8List?> read(String key)async=>null;
  @override Future<void> write(String key,Uint8List clearBytes)async{}
  @override Future<void> remove(String key)async{}
}

void main(){
  testWidgets('a note attachment link resolves same folder before ambiguous basenames',(tester)async{
    final vault=VaultController()..ready=true..store=_DraftStore();
    VaultDocument doc(String path,String content)=>VaultDocument(path:path,bytes:vault.parser.encode(content),modifiedAt:DateTime(2026));
    vault.index.rebuild([
      doc('Folder/Note.md','# Note\n[[a.txt]]'),
      doc('Folder/a.txt','A'),doc('Other/a.txt','B'),
    ]);
    await tester.pumpWidget(ProviderScope(overrides:[
      vaultControllerProvider.overrideWith((ref)=>vault),
    ],child:MaterialApp(home:NoteScreen(note:vault.index.byPath('Folder/Note.md')!))));
    await tester.pumpAndSettle();
    tester.widget<MarkdownBody>(find.byType(MarkdownBody).first).onTapLink!('a.txt','vault:a.txt',null);
    await tester.pumpAndSettle();
    expect(find.text('Сведения о файле'),findsOneWidget);
    expect(find.text('Folder/a.txt'),findsOneWidget);
    expect(find.text('Other/a.txt'),findsNothing);
    expect(tester.takeException(),isNull);
  });
  testWidgets('ambiguous and external link targets never open arbitrary local files',(tester)async{
    final vault=VaultController()..ready=true..store=_DraftStore();
    VaultDocument doc(String path,String content)=>VaultDocument(path:path,bytes:vault.parser.encode(content),modifiedAt:DateTime(2026));
    vault.index.rebuild([
      doc('Note.md','# Note\n[[a.txt]]'),
      doc('Folder/a.txt','A'),doc('Other/a.txt','B'),
    ]);
    await tester.pumpWidget(ProviderScope(overrides:[
      vaultControllerProvider.overrideWith((ref)=>vault),
    ],child:MaterialApp(home:NoteScreen(note:vault.index.byPath('Note.md')!))));
    await tester.pumpAndSettle();
    final onTap=tester.widget<MarkdownBody>(find.byType(MarkdownBody).first).onTapLink!;
    onTap('a.txt','vault:a.txt',null);
    await tester.pumpAndSettle();
    expect(find.text('Сведения о файле'),findsNothing);
    expect(find.textContaining('Неоднозначная ссылка'),findsOneWidget);
    onTap('external','https://example.test/a.txt',null);await tester.pumpAndSettle();
    expect(find.text('Сведения о файле'),findsNothing);
    expect(tester.takeException(),isNull);
  });
}
