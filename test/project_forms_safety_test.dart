import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pavel_vault/src/app/providers.dart';
import 'package:pavel_vault/src/app/sync_controller.dart';
import 'package:pavel_vault/src/app/vault_controller.dart';
import 'package:pavel_vault/src/core/crypto/encrypted_object_store.dart';
import 'package:pavel_vault/src/core/vault/vault_models.dart';
import 'package:pavel_vault/src/features/projects/project_forms.dart';

class _FormVault extends VaultController {
  @override
  Future<VaultDocument?> read(String path) async => null;
}

class _FormSync extends SyncController {
  _FormSync(super.vault);
  final writes = <String>[];
  @override
  Future<void> saveNote(String path, String source) async { writes.add(path); }
}

void main() {
  testWidgets('scoped project task form refuses a name collision introduced after opening',(tester)async{
    final vault=_FormVault()..ready=true..store=EncryptedObjectStore();
    final sync=_FormSync(vault);
    VaultDocument project(String path)=>VaultDocument(path:path,bytes:vault.parser.encode('---\ntype: project\nproject: Alpha\n---\n# Alpha'),modifiedAt:DateTime(2026));
    const path='Projects/Alpha/_Project.md';
    vault.index.rebuild([project(path)]);
    await tester.pumpWidget(ProviderScope(overrides:[
      vaultControllerProvider.overrideWith((ref)=>vault),
      syncControllerProvider.overrideWith((ref)=>sync),
    ],child:const MaterialApp(home:CreateTaskScreen(projects:['Alpha'],initialProject:'Alpha',expectedProjectPath:path))));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextFormField,'Задача'),'New task');
    vault.index.rebuild([project(path),project('Archive/Alpha/_Project.md')]);
    final save=find.widgetWithText(FilledButton,'Создать задачу');
    await tester.scrollUntilVisible(save,180,scrollable:find.byType(Scrollable).first);
    await tester.ensureVisible(save);await tester.pumpAndSettle();
    await tester.tap(save);await tester.pumpAndSettle();
    expect(sync.writes,isEmpty);
    expect(find.textContaining('Исходный проект изменился'),findsOneWidget);
  });

  testWidgets('task form tolerates duplicate and unavailable project choices', (tester) async {
    final vault = _FormVault()..ready = true..store = EncryptedObjectStore();
    final sync = _FormSync(vault);
    await tester.pumpWidget(ProviderScope(overrides: [
      vaultControllerProvider.overrideWith((ref) => vault),
      syncControllerProvider.overrideWith((ref) => sync),
    ], child: const MaterialApp(home: CreateTaskScreen(projects: ['Alpha', 'Alpha'], initialProject: 'Alpha'))));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('Новая задача'), findsOneWidget);
  });

  testWidgets('project note form handles removed initial project', (tester) async {
    final vault = _FormVault()..ready = true..store = EncryptedObjectStore();
    final sync = _FormSync(vault);
    await tester.pumpWidget(ProviderScope(overrides: [
      vaultControllerProvider.overrideWith((ref) => vault),
      syncControllerProvider.overrideWith((ref) => sync),
    ], child: const MaterialApp(home: CreateProjectNoteScreen(projects: ['Alpha'], initialProject: 'Removed'))));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('project created from previous workspace is rejected without writing into current workspace', (tester) async {
    final vault = _FormVault()..ready = true..store = EncryptedObjectStore();
    final sync = _FormSync(vault);
    await tester.pumpWidget(ProviderScope(overrides: [
      vaultControllerProvider.overrideWith((ref) => vault),
      syncControllerProvider.overrideWith((ref) => sync),
    ], child: const MaterialApp(home: CreateProjectScreen())));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).first, 'Private project');
    vault.store = EncryptedObjectStore();
    await tester.ensureVisible(find.text('Создать проект'));
    await tester.tap(find.text('Создать проект'));
    await tester.pumpAndSettle();
    expect(sync.writes, isEmpty);
    expect(find.text('Private project'), findsOneWidget);
    expect(find.textContaining('Хранилище было переключено'), findsOneWidget);
  });
}
