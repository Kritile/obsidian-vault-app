import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/services.dart';
import 'package:pavel_vault/src/app/providers.dart';
import 'package:pavel_vault/src/app/sync_controller.dart';
import 'package:pavel_vault/src/app/vault_controller.dart';
import 'package:pavel_vault/src/core/crypto/encrypted_object_store.dart';
import 'package:pavel_vault/src/core/vault/vault_models.dart';
import 'package:pavel_vault/src/features/vault/note_screen.dart';

class _DraftStore extends EncryptedObjectStore {
  final values = <String, Uint8List>{};
  @override
  Future<Uint8List?> read(String key) async => values[key];
  @override
  Future<void> write(String key, Uint8List clearBytes) async {
    values[key] = Uint8List.fromList(clearBytes);
  }
  @override
  Future<void> remove(String key) async { values.remove(key); }
}

class _RevisionSync extends SyncController {
  _RevisionSync(super.vault);
  int unguarded = 0;
  int guarded = 0;
  int moves = 0;
  int deletes = 0;
  int unguardedDeletes = 0;
  int unguardedMoves = 0;
  String? hash;
  EncryptedObjectStore? store;
  @override
  Future<void> saveNote(String path, String source) async { unguarded++; }
  @override
  Future<void> moveNote(String from,String to) async { unguardedMoves++; }
  @override
  Future<void> deleteNote(String path) async { unguardedDeletes++; }
  @override
  Future<void> moveEditedNote(String from,String to,{
    required String expectedHash,required EncryptedObjectStore expectedStore,
  }) async { moves++;hash=expectedHash;store=expectedStore;throw const NoteRevisionChanged(); }
  @override
  Future<void> deleteEditedNote(String path,{
    required String expectedHash,required EncryptedObjectStore expectedStore,
  }) async { deletes++;hash=expectedHash;store=expectedStore;throw const NoteRevisionChanged(); }
  @override
  Future<String> saveEditedNote(String path, String source, {
    required String expectedHash, required EncryptedObjectStore expectedStore,
  }) async {
    guarded++;
    hash = expectedHash;
    store = expectedStore;
    throw const NoteRevisionChanged();
  }
}

void main() {
  testWidgets('240px editor preserves visible save and compact disabled actions, copies exact draft',(tester)async{
    await tester.binding.setSurfaceSize(const Size(240,800));
    addTearDown(()=>tester.binding.setSurfaceSize(null));
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform,(call)async{
      if(call.method=='Clipboard.setData')copied=(call.arguments as Map)['text'] as String?;
      return null;
    });
    addTearDown(()=>tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform,null));
    final vault=VaultController()..ready=true..store=_DraftStore();
    final note=vault.parser.parse(VaultDocument(path:'Folder/Note.md',bytes:vault.parser.encode('# Original'),
      modifiedAt:DateTime(2026),contentHash:'original-hash'));
    final sync=_RevisionSync(vault);
    await tester.pumpWidget(ProviderScope(overrides:[
      vaultControllerProvider.overrideWith((ref)=>vault),syncControllerProvider.overrideWith((ref)=>sync),
    ],child:MaterialApp(home:NoteScreen(note:note))));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.edit_outlined));await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField),'# Dirty draft');
    await tester.pump();
    expect(find.byIcon(Icons.save_outlined),findsOneWidget);
    expect(find.byTooltip('Действия заметки'),findsOneWidget);
    await tester.tap(find.byTooltip('Действия заметки'));await tester.pumpAndSettle();
    final move=find.ancestor(of:find.text('Переименовать или переместить'),matching:find.byWidgetPredicate((w)=>w is PopupMenuItem));
    final remove=find.ancestor(of:find.text('Удалить заметку'),matching:find.byWidgetPredicate((w)=>w is PopupMenuItem));
    expect(tester.widget<PopupMenuItem>(move).enabled,isFalse);
    expect(tester.widget<PopupMenuItem>(remove).enabled,isFalse);
    await tester.tap(find.text('Копировать текущий текст'));await tester.pumpAndSettle();
    expect(copied,'# Dirty draft');
    ScaffoldMessenger.of(tester.element(find.byType(NoteScreen))).clearSnackBars();await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Действия заметки'));await tester.pumpAndSettle();
    await tester.tap(find.text('Копировать путь'));await tester.pumpAndSettle();
    expect(copied,'Folder/Note.md');
    ScaffoldMessenger.of(tester.element(find.byType(NoteScreen))).clearSnackBars();await tester.pumpAndSettle();
    vault.store=_DraftStore();
    await tester.tap(find.byTooltip('Действия заметки'));await tester.pumpAndSettle();
    await tester.tap(find.text('Копировать текущий текст'));await tester.pumpAndSettle();
    expect(copied,'Folder/Note.md');
    expect(find.textContaining('Не удалось скопировать'),findsOneWidget);
    expect(sync.guarded,0);
    expect(tester.takeException(),isNull);
    await tester.pumpWidget(const SizedBox());await tester.pump();
  });

  testWidgets('Markdown toolbar updates the active draft selection on a narrow phone',(tester)async{
    await tester.binding.setSurfaceSize(const Size(240,800));
    addTearDown(()=>tester.binding.setSurfaceSize(null));
    final vault=VaultController()..ready=true..store=_DraftStore();
    final note=vault.parser.parse(VaultDocument(path:'Toolbar.md',bytes:vault.parser.encode('# Test'),
      modifiedAt:DateTime(2026),contentHash:'original-hash'));
    await tester.pumpWidget(ProviderScope(overrides:[
      vaultControllerProvider.overrideWith((ref)=>vault),
      syncControllerProvider.overrideWith((ref)=>_RevisionSync(vault)),
    ],child:MaterialApp(home:NoteScreen(note:note))));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.edit_outlined));await tester.pumpAndSettle();
    final field=find.byType(TextField);
    await tester.enterText(field,'# Test');
    final controller=tester.widget<TextField>(field).controller!;
    controller.selection=const TextSelection(baseOffset:2,extentOffset:6);
    await tester.tap(find.byTooltip('Полужирный'));await tester.pumpAndSettle();
    expect(controller.text,'# **Test**');
    expect(controller.selection.start,4);
    expect(tester.takeException(),isNull);
  });

  testWidgets('dirty note disables destructive actions until saved', (tester) async {
    final vault = VaultController()..ready=true..store=_DraftStore();
    final note=vault.parser.parse(VaultDocument(path:'Note.md',bytes:vault.parser.encode('# Original'),
      modifiedAt:DateTime(2026),contentHash:'original-hash'));
    final sync=_RevisionSync(vault);
    await tester.pumpWidget(ProviderScope(overrides:[
      vaultControllerProvider.overrideWith((ref)=>vault),syncControllerProvider.overrideWith((ref)=>sync),
    ],child:MaterialApp(home:NoteScreen(note:note))));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.edit_outlined));await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField),'# Dirty draft');
    await tester.pump();
    expect(tester.widget<IconButton>(find.widgetWithIcon(IconButton,Icons.delete_outline)).onPressed,isNull);
    expect(tester.widget<IconButton>(find.widgetWithIcon(IconButton,Icons.drive_file_move_outline)).onPressed,isNull);
    await tester.pumpWidget(const SizedBox());await tester.pump();
  });

  testWidgets('confirmed rename uses original note revision and route-owned text field', (tester) async {
    final vault=VaultController()..ready=true..store=_DraftStore();
    final note=vault.parser.parse(VaultDocument(path:'Note.md',bytes:vault.parser.encode('# Original'),
      modifiedAt:DateTime(2026),contentHash:'original-hash'));
    final sync=_RevisionSync(vault);
    await tester.pumpWidget(ProviderScope(overrides:[
      vaultControllerProvider.overrideWith((ref)=>vault),syncControllerProvider.overrideWith((ref)=>sync),
    ],child:MaterialApp(home:NoteScreen(note:note))));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.drive_file_move_outline));await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField),'Moved.md');
    await tester.tap(find.text('Переместить'));await tester.pumpAndSettle();
    expect(sync.unguardedMoves,0);
    expect(sync.moves,1);
    expect(sync.hash,'original-hash');
    expect(tester.takeException(),isNull);
  });

  testWidgets('confirmed delete refuses a newer note revision', (tester) async {
    final vault=VaultController()..ready=true..store=_DraftStore();
    final note=vault.parser.parse(VaultDocument(path:'Note.md',bytes:vault.parser.encode('# Original'),
      modifiedAt:DateTime(2026),contentHash:'original-hash'));
    final sync=_RevisionSync(vault);
    await tester.pumpWidget(ProviderScope(overrides:[
      vaultControllerProvider.overrideWith((ref)=>vault),syncControllerProvider.overrideWith((ref)=>sync),
    ],child:MaterialApp(home:NoteScreen(note:note))));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.delete_outline));await tester.pumpAndSettle();
    await tester.tap(find.text('Удалить'));await tester.pumpAndSettle();
    expect(sync.unguardedDeletes,0);
    expect(sync.deletes,1);
    expect(sync.hash,'original-hash');
    expect(find.textContaining('Заметка изменилась'),findsOneWidget);
  });

  testWidgets('stale editor submit uses captured revision and leaves draft editable', (tester) async {
    final vault = VaultController()..ready = true;
    final store = _DraftStore();
    vault.store = store;
    final note = vault.parser.parse(VaultDocument(
      path: 'Note.md', bytes: vault.parser.encode('# Original'),
      modifiedAt: DateTime(2026), contentHash: 'original-hash',
    ));
    final sync = _RevisionSync(vault);
    await tester.pumpWidget(ProviderScope(overrides: [
      vaultControllerProvider.overrideWith((ref) => vault),
      syncControllerProvider.overrideWith((ref) => sync),
    ], child: MaterialApp(home: NoteScreen(note: note))));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.edit_outlined));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '# Unsaved draft');
    await tester.tap(find.byIcon(Icons.save_outlined));
    await tester.pumpAndSettle();
    expect(sync.unguarded, 0);
    expect(sync.guarded, 1);
    expect(sync.hash, 'original-hash');
    expect(sync.store, same(store));
    expect(find.text('# Unsaved draft'), findsOneWidget);
    expect(find.textContaining('Заметка изменилась'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  });

  testWidgets('stale checkbox uses captured revision rather than overwriting newer note', (tester) async {
    final vault = VaultController()..ready = true;
    final store = _DraftStore();
    vault.store = store;
    final note = vault.parser.parse(VaultDocument(
      path: 'Note.md', bytes: vault.parser.encode('# Original\n- [ ] Task'),
      modifiedAt: DateTime(2026), contentHash: 'original-hash',
    ));
    final sync = _RevisionSync(vault);
    await tester.pumpWidget(ProviderScope(overrides: [
      vaultControllerProvider.overrideWith((ref) => vault),
      syncControllerProvider.overrideWith((ref) => sync),
    ], child: MaterialApp(home: NoteScreen(note: note))));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(Checkbox));
    await tester.pumpAndSettle();
    expect(sync.unguarded, 0);
    expect(sync.guarded, 1);
    expect(sync.hash, 'original-hash');
    expect(tester.widget<Checkbox>(find.byType(Checkbox)).value, false);
    expect(find.textContaining('Заметка изменилась'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  });
}
