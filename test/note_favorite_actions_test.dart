import 'dart:typed_data';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pavel_vault/src/app/providers.dart';
import 'package:pavel_vault/src/app/report_controller.dart';
import 'package:pavel_vault/src/app/session_controller.dart';
import 'package:pavel_vault/src/app/settings_controller.dart';
import 'package:pavel_vault/src/app/sync_controller.dart';
import 'package:pavel_vault/src/app/vault_controller.dart';
import 'package:pavel_vault/src/core/crypto/credential_store.dart';
import 'package:pavel_vault/src/core/crypto/encrypted_object_store.dart';
import 'package:pavel_vault/src/core/vault/vault_models.dart';
import 'package:pavel_vault/src/core/vault/workspace_navigation.dart';
import 'package:pavel_vault/src/features/vault/note_screen.dart';

class _LocalStore extends EncryptedObjectStore{
  final values=<String,Uint8List>{};
  @override Future<Uint8List?> read(String key)async=>values[key];
  @override Future<void> write(String key,Uint8List bytes)async{values[key]=Uint8List.fromList(bytes);}
  @override Future<void> remove(String key)async{values.remove(key);}
}
void main(){
 testWidgets('note find and source are hidden when the session is locked',(tester)async{
   final local=_LocalStore(),vault=VaultController()..ready=true..store=local;
   final note=vault.parser.parse(VaultDocument(path:'Notes/Private.md',
     bytes:vault.parser.encode('# Synthetic private note\n\nPrivate phrase'),modifiedAt:DateTime.utc(2026,12,25)));
   final credentials=CredentialStore(),sync=SyncController(vault);
   final settings=SettingsController(credentials,vault);
   final session=SessionController(credentials:credentials,vault:vault,sync:sync,
     settings:settings,reports:ReportController(vault))..activeProfileId=localWorkspaceId..initialized=true;
   await tester.pumpWidget(ProviderScope(overrides:[
     vaultControllerProvider.overrideWith((ref)=>vault),
     syncControllerProvider.overrideWith((ref)=>sync),
     sessionControllerProvider.overrideWith((ref)=>session),
   ],child:MaterialApp(home:NoteScreen(note:note))));
   await tester.pumpAndSettle();
   await tester.tap(find.byTooltip('Действия заметки'));await tester.pumpAndSettle();
   await tester.tap(find.text('Найти в заметке'));await tester.pumpAndSettle();
   await tester.enterText(find.widgetWithText(TextField,'Найти'),'Private phrase');await tester.pumpAndSettle();
   session.lock();await tester.pumpAndSettle();
   expect(find.text('Private phrase'),findsNothing);
   expect(find.text('Хранилище закрыто или переключено'),findsOneWidget);
   expect(find.byType(EditableText),findsNothing);
   expect(tester.takeException(),isNull);
   await tester.pumpWidget(const SizedBox.shrink());
 });

 testWidgets('note find opens from reading view, counts and navigates to visible exact matches without editing on Fold',(tester)async{
   await tester.binding.setSurfaceSize(const Size(240,800));
   addTearDown(()=>tester.binding.setSurfaceSize(null));
   final local=_LocalStore(),vault=VaultController()..ready=true..store=local;
   final long=List.generate(60,(i)=>'Paragraph $i with more text.').join('\n\n');
   final source='# Search\n\n😀 Needle\n\n$long\n\nneedle at end.';
   final note=vault.parser.parse(VaultDocument(path:'Notes/Search.md',
     bytes:vault.parser.encode(source),modifiedAt:DateTime.utc(2026,12,25)));
   final credentials=CredentialStore(),sync=SyncController(vault);
   final settings=SettingsController(credentials,vault);
   final session=SessionController(credentials:credentials,vault:vault,sync:sync,
     settings:settings,reports:ReportController(vault))..activeProfileId=localWorkspaceId..initialized=true;
   await tester.pumpWidget(ProviderScope(overrides:[
     vaultControllerProvider.overrideWith((ref)=>vault),
     syncControllerProvider.overrideWith((ref)=>sync),
     sessionControllerProvider.overrideWith((ref)=>session),
   ],child:MaterialApp(home:NoteScreen(note:note))));
   await tester.pumpAndSettle();
   await tester.tap(find.byTooltip('Действия заметки'));await tester.pumpAndSettle();
   await tester.tap(find.text('Найти в заметке'));await tester.pumpAndSettle();
   await tester.enterText(find.widgetWithText(TextField,'Найти'),'needle');await tester.pumpAndSettle();
   expect(find.text('0 из 2'),findsOneWidget);
   final next=find.byTooltip('Следующее совпадение'),previous=find.byTooltip('Предыдущее совпадение');
   final editor=find.byWidgetPredicate((w)=>w is EditableText&&w.controller.text==source);
   await tester.tap(next);await tester.pumpAndSettle();
   expect(tester.state<EditableTextState>(editor).widget.controller.selection.baseOffset,source.indexOf('Needle'));
   expect(find.text('1 из 2'),findsOneWidget);
   await tester.tap(next);await tester.pumpAndSettle();
   final state=tester.state<EditableTextState>(editor);
   final offset=source.lastIndexOf('needle');
   expect(state.widget.controller.selection.baseOffset,offset);
   expect(find.text('2 из 2'),findsOneWidget);
   final caret=state.renderEditable.getLocalRectForCaret(TextPosition(offset:offset));
   expect(caret.top,greaterThanOrEqualTo(-4));
   expect(caret.bottom,lessThanOrEqualTo(state.renderEditable.size.height+4));
   await tester.tap(previous);await tester.pumpAndSettle();
   expect(state.widget.controller.selection.baseOffset,source.indexOf('Needle'));
   await tester.tap(find.byTooltip('Учитывать регистр'));await tester.pumpAndSettle();
   expect(find.text('0 из 1'),findsOneWidget);
   await tester.tap(next);await tester.pumpAndSettle();
   expect(state.widget.controller.selection.baseOffset,offset);
   expect(state.widget.controller.text,source);
   expect(tester.takeException(),isNull);
   await tester.pumpWidget(const SizedBox.shrink());
 });

 testWidgets('outlining actual duplicate headings opens source editor at exact location without modifying text',(tester)async{
   await tester.binding.setSurfaceSize(const Size(240,720));
   addTearDown(()=>tester.binding.setSurfaceSize(null));
   final local=_LocalStore(),vault=VaultController();
   vault.ready=true;vault.store=local;
   final long=List.generate(45,(i)=>'Paragraph $i with more text.').join('\n\n');
   final source='---\ntags: [demo]\n# YAML hidden\n---\n# Top\n\n## Repeat\n\n$long\n\n```md\n## Code hidden\n```\n\n## Repeat\n\nEnd.';
   final note=vault.parser.parse(VaultDocument(path:'Notes/Outline.md',
     bytes:vault.parser.encode(source),modifiedAt:DateTime.utc(2026,12,25)));
   final credentials=CredentialStore(),sync=SyncController(vault);
   final settings=SettingsController(credentials,vault);
   final session=SessionController(credentials:credentials,vault:vault,sync:sync,
     settings:settings,reports:ReportController(vault))..activeProfileId=localWorkspaceId..initialized=true;
   await tester.pumpWidget(ProviderScope(overrides:[
     vaultControllerProvider.overrideWith((ref)=>vault),
     syncControllerProvider.overrideWith((ref)=>sync),
     sessionControllerProvider.overrideWith((ref)=>session),
   ],child:MaterialApp(home:NoteScreen(note:note))));
   await tester.pumpAndSettle();
   await tester.tap(find.byTooltip('Действия заметки'));await tester.pumpAndSettle();
   await tester.tap(find.text('Оглавление'));await tester.pumpAndSettle();
   final dialog=find.byType(Dialog);
   expect(find.descendant(of:dialog,matching:find.text('Repeat')),findsNWidgets(2));
   expect(find.descendant(of:dialog,matching:find.text('Code hidden')),findsNothing);
   expect(find.descendant(of:dialog,matching:find.text('YAML hidden')),findsNothing);
   await tester.tap(find.descendant(of:dialog,matching:find.text('Repeat')).last);
   await tester.pumpAndSettle();
   final editor=find.byType(EditableText);
   expect(editor,findsOneWidget);
   final state=tester.state<EditableTextState>(editor);
   final offset=source.lastIndexOf('## Repeat');
   expect(state.widget.controller.text,source);
   expect(state.widget.controller.selection.baseOffset,offset);
   final caret=state.renderEditable.getLocalRectForCaret(TextPosition(offset:offset));
   expect(caret.top,greaterThanOrEqualTo(-4));
   expect(caret.bottom,lessThanOrEqualTo(state.renderEditable.size.height+4));
   expect(tester.takeException(),isNull);
 });
 testWidgets('opening notes records exact recent paths locally and excludes private notes',(tester)async{
   final local=_LocalStore();
   final vault=VaultController()..ready=true..store=local;
   final credentials=CredentialStore(),sync=SyncController(vault);
   final settings=SettingsController(credentials,vault);
   final session=SessionController(credentials:credentials,vault:vault,sync:sync,
     settings:settings,reports:ReportController(vault))..activeProfileId=localWorkspaceId..initialized=true;
   Future<void> open(String path,String content)async{
     final note=vault.parser.parse(VaultDocument(path:path,bytes:vault.parser.encode(content),modifiedAt:DateTime.utc(2026,12,25)));
     await tester.pumpWidget(ProviderScope(overrides:[
       vaultControllerProvider.overrideWith((ref)=>vault),
       syncControllerProvider.overrideWith((ref)=>sync),
       sessionControllerProvider.overrideWith((ref)=>session),
     ],child:MaterialApp(home:NoteScreen(key:ValueKey(path),note:note))));
     await tester.pumpAndSettle();
   }
   await open('A/First.md','# First');
   await open('B/Second.md','# Second');
   await open('A/First.md','# First');
   await open('Archive/Old.md','# Old');
   await open('Notes/Secret.md','---\ntags: [secret]\n---\n# Secret');
   const key='__vellum_workspace_recent_v1__';
   expect(local.values[key],isNotNull);
   expect(jsonDecode(utf8.decode(local.values[key]!)),['A/First.md','B/Second.md']);
   expect(tester.takeException(),isNull);
 });
 test('wiki links preserve full folder path and reject broken syntax',(){
   expect(workspaceWikiLink('A/Note.md'),'[[A/Note]]');
   expect(workspaceWikiLink('A/Table.base'),'[[A/Table.base]]');
   expect(workspaceWikiLink('A/Note#heading.md'),isNull);
   expect(workspaceWikiLink('../outside.md'),isNull);
 });
 testWidgets('note favorites use existing local pins and reject profile switch',(tester)async{
   final old=_LocalStore(),replacement=_LocalStore();
   final vault=VaultController()..ready=true..store=old;
   final note=vault.parser.parse(VaultDocument(path:'Folder/Note.md',
     bytes:vault.parser.encode('# Note'),modifiedAt:DateTime.utc(2026,12,24)));
   final credentials=CredentialStore(),sync=SyncController(vault);
   final settings=SettingsController(credentials,vault);
   final session=SessionController(credentials:credentials,vault:vault,sync:sync,
     settings:settings,reports:ReportController(vault))..activeProfileId=localWorkspaceId..initialized=true;
   final previous='Folder/Another.md';
   old.values[workspacePinsKey]=WorkspacePins([previous]).encode();
   await tester.pumpWidget(ProviderScope(overrides:[
     vaultControllerProvider.overrideWith((ref)=>vault),
     syncControllerProvider.overrideWith((ref)=>sync),
     sessionControllerProvider.overrideWith((ref)=>session),
   ],child:MaterialApp(home:NoteScreen(note:note))));
   await tester.pumpAndSettle();
   Future<void> open()async{
      await tester.tap(find.byTooltip('Действия заметки'));await tester.pumpAndSettle();
      await tester.tap(find.text('Избранное'));await tester.pumpAndSettle();
   }
   await open();
   await tester.tap(find.text('Добавить в избранное'));await tester.pumpAndSettle();
   expect(WorkspacePins.decode(old.values[workspacePinsKey]).paths,
     ['Folder/Note.md',previous]);
   await open();
   vault.store=replacement;session.activeProfileId='new-profile';
   await tester.tap(find.text('Убрать из избранного'));await tester.pumpAndSettle();
   expect(WorkspacePins.decode(old.values[workspacePinsKey]).paths,
     ['Folder/Note.md',previous]);
   expect(replacement.values[workspacePinsKey],isNull);
   expect(tester.takeException(),isNull);
 });

 testWidgets('reading mode narrows the preview and remains reversible',(tester)async{
   tester.view.devicePixelRatio=1;
   tester.view.physicalSize=const Size(1280,900);
   addTearDown(tester.view.resetDevicePixelRatio);
   addTearDown(tester.view.resetPhysicalSize);
   final vault=VaultController()..ready=true..store=_LocalStore();
   final note=vault.parser.parse(VaultDocument(path:'Folder/Reading.md',
     bytes:vault.parser.encode('# Reading\n\nSome text.'),modifiedAt:DateTime.utc(2026,12,24)));
   final credentials=CredentialStore(),sync=SyncController(vault);
   final settings=SettingsController(credentials,vault);
   final session=SessionController(credentials:credentials,vault:vault,sync:sync,
     settings:settings,reports:ReportController(vault))..activeProfileId=localWorkspaceId..initialized=true;
   await tester.pumpWidget(ProviderScope(overrides:[
     vaultControllerProvider.overrideWith((ref)=>vault),
     syncControllerProvider.overrideWith((ref)=>sync),
     sessionControllerProvider.overrideWith((ref)=>session),
   ],child:MaterialApp(home:NoteScreen(note:note))));
   await tester.pumpAndSettle();
   await tester.tap(find.byTooltip('Действия заметки'));await tester.pumpAndSettle();
   await tester.tap(find.text('Режим чтения'));await tester.pumpAndSettle();
   final column=find.byKey(const ValueKey('note-reading-column'));
   expect(tester.getSize(column).width,lessThanOrEqualTo(800));
   expect(find.text('Some text.'),findsOneWidget);
   await tester.tap(find.byTooltip('Действия заметки'));await tester.pumpAndSettle();
   await tester.tap(find.text('Обычный просмотр'));await tester.pumpAndSettle();
   expect(tester.getSize(column).width,greaterThan(1000));
   expect(tester.takeException(),isNull);
 });
}
