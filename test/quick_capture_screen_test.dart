import 'dart:async';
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
import 'package:pavel_vault/src/core/sync/webdav_profile.dart';
import 'package:pavel_vault/src/core/vault/vault_models.dart';
import 'package:pavel_vault/src/features/quick_capture/capture_routes.dart';
import 'package:pavel_vault/src/features/quick_capture/capture_bridge.dart';

void main() {
  testWidgets('locking while a capture picker is open hides its contents and defers the draft',(tester)async{
    final fixture=_Fixture();
    fixture.vault.seedCatalogue(['Notes/PrivateFolder/Existing.md']);
    await tester.pumpWidget(fixture.app());
    await tester.tap(find.text('Capture'));await tester.pumpAndSettle();
    await tester.tap(find.text('Папка заметки'));await tester.pumpAndSettle();
    expect(find.text('Notes/PrivateFolder'),findsOneWidget);
    fixture.session.lock();await tester.pumpAndSettle();
    expect(find.text('Notes/PrivateFolder'),findsNothing);
    expect(find.text('External body'),findsNothing);
    expect(fixture.handled,isFalse);
    expect(fixture.vault.files,isEmpty);
    await tester.pumpWidget(const SizedBox.shrink());
    final template=_Fixture();
    template.vault.seedTemplates({'Templates/Private.md':'## Synthetic private preview'});
    await tester.pumpWidget(template.app(shared:false));
    await tester.tap(find.text('Capture'));await tester.pumpAndSettle();
    await tester.tap(find.text('Вставить шаблон'));await tester.pumpAndSettle();
    await tester.tap(find.text('Private'));await tester.pumpAndSettle();
    expect(find.textContaining('Synthetic private preview'),findsOneWidget);
    template.session.lock();await tester.pumpAndSettle();
    expect(find.textContaining('Synthetic private preview'),findsNothing);
    expect(find.text('External body'),findsNothing);
    expect(template.handled,isFalse);
    expect(template.vault.files,isEmpty);
    expect(tester.takeException(),isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('static local template is explicitly previewed and appended without importing YAML or executing scripts',(tester)async{
    final fixture=_Fixture();
    fixture.vault.seedTemplates({
      'Templates/Meeting.md':'---\ntags: [template-only]\n---\n# {{title}}\n\n## План\n- [ ] Обсудить\nДата: {{date}}',
      'Templates/Dynamic.md':'<%* await tp.file.rename("example") %>\n## Dynamic',
    });
    await tester.binding.setSurfaceSize(const Size(240,800));
    addTearDown(()=>tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(fixture.app(shared:false));
    await tester.tap(find.text('Capture'));await tester.pumpAndSettle();
    await tester.tap(find.text('Вставить шаблон'));await tester.pumpAndSettle();
    expect(tester.takeException(),isNull,reason:'Narrow template picker layout');
    expect(find.text('Dynamic'),findsOneWidget);
    expect(tester.widget<ListTile>(find.widgetWithText(ListTile,'Dynamic')).onTap,isNull);
    await tester.enterText(find.widgetWithText(TextField,'Найти шаблон'),'Meeting');
    await tester.pumpAndSettle();
    final meeting=find.widgetWithText(ListTile,'Meeting');
    expect(meeting.hitTestable(),findsOneWidget);
    await tester.tap(meeting.hitTestable());await tester.pumpAndSettle();
    expect(find.text('Предпросмотр шаблона'),findsOneWidget);
    expect(find.textContaining('## План'),findsOneWidget);
    await tester.tap(find.text('Вставить в заметку'));await tester.pumpAndSettle();
    final body=find.widgetWithText(TextFormField,'Текст заметки');
    final content=tester.widget<TextFormField>(body).controller!.text;
    expect(content,startsWith('External body\n\n## План'));
    expect(content,isNot(contains('{{date}}')));
    expect(content,isNot(contains('template-only')));
    expect(content,isNot(contains('# Shared subject')));
    final submit=find.widgetWithText(FilledButton,'Сохранить');
    await tester.ensureVisible(submit);await tester.tap(submit);await tester.pumpAndSettle();
    final note=fixture.vault.files.values.single;
    expect(note.text,contains(content));
    expect(note.text,isNot(contains('template-only')));
    expect(fixture.vault.templateFiles['Templates/Meeting.md']!.text,contains('{{date}}'));
    expect(tester.takeException(),isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('a changed template is not silently inserted after preview and shared notes cannot apply templates',(tester)async{
    final fixture=_Fixture();
    fixture.vault.seedTemplates({'Templates/Meeting.md':'## Before'});
    await tester.pumpWidget(fixture.app(shared:false));
    await tester.tap(find.text('Capture'));await tester.pumpAndSettle();
    await tester.tap(find.text('Вставить шаблон'));await tester.pumpAndSettle();
    await tester.tap(find.text('Meeting'));await tester.pumpAndSettle();
    fixture.vault.seedTemplates({'Templates/Meeting.md':'## After'});
    await tester.tap(find.text('Вставить в заметку'));await tester.pumpAndSettle();
    expect(find.textContaining('Шаблон изменился'),findsOneWidget);
    expect(tester.widget<TextFormField>(find.widgetWithText(TextFormField,'Текст заметки')).controller!.text,'External body');
    expect(fixture.vault.files,isEmpty);
    await tester.pumpWidget(const SizedBox.shrink());
    final shared=_Fixture();
    shared.vault.seedTemplates({'Templates/Meeting.md':'## Before'});
    await tester.pumpWidget(shared.app());
    await tester.tap(find.text('Capture'));await tester.pumpAndSettle();
    expect(find.text('Вставить шаблон'),findsNothing);
    expect(tester.takeException(),isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('folder removed during async path lookup cannot receive a quick note',(tester)async{
    final fixture=_Fixture();
    fixture.vault.seedCatalogue(['Notes/Technical/Existing.md']);
    await tester.pumpWidget(fixture.app());
    await tester.tap(find.text('Capture'));await tester.pumpAndSettle();
    await tester.tap(find.text('Папка заметки'));await tester.pumpAndSettle();
    await tester.tap(find.text('Notes/Technical'));await tester.pumpAndSettle();
    fixture.vault.beforeRead=()=>fixture.vault.seedCatalogue([]);
    final submit=find.widgetWithText(FilledButton,'Сохранить');
    await tester.ensureVisible(submit);await tester.tap(submit);await tester.pumpAndSettle();
    expect(fixture.vault.files,isEmpty);
    expect(find.textContaining('Выбранная папка больше недоступна'),findsOneWidget);
    expect(find.text('External body'),findsOneWidget);
    expect(fixture.handled,isNull);
    expect(tester.takeException(),isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('quick capture selects an existing ordinary folder offline and keeps shared text literal',(tester)async{
    final fixture=_Fixture();
    fixture.vault.seedCatalogue(['Notes/Technical/Existing.md','Archive/Old/Hidden.md','Templates/Example.md',
      'Daily/24 December 2026.md','Areas/Книги/Book.md','Resources/Settings/Secret.md']);
    await tester.binding.setSurfaceSize(const Size(240,800));
    addTearDown(()=>tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(fixture.app());
    await tester.tap(find.text('Capture'));await tester.pumpAndSettle();
    await tester.tap(find.text('Папка заметки'));await tester.pumpAndSettle();
    expect(find.text('Notes/Technical'),findsOneWidget);
    expect(find.text('Archive/Old'),findsNothing);
    expect(find.text('Templates'),findsNothing);
    expect(find.text('Areas/Книги'),findsNothing);
    final folderSearch=find.widgetWithText(TextField,'Найти папку');
    await tester.enterText(folderSearch,'technical');await tester.pumpAndSettle();
    await tester.tap(find.text('Notes/Technical'));await tester.pumpAndSettle();
    expect(find.text('Notes/Technical'),findsOneWidget);
    final submit=find.widgetWithText(FilledButton,'Сохранить');
    await tester.ensureVisible(submit);await tester.tap(submit);await tester.pumpAndSettle();
    expect(fixture.handled,isTrue);
    final note=fixture.vault.files.values.single;
    expect(note.path,startsWith('Notes/Technical/'));
    expect(note.text,contains('capture_source: "android-share"'));
    expect(note.text,contains('```text\nExternal body\n```'));
    expect(tester.takeException(),isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('removed selected note folder refuses save and preserves draft until user selects fallback',(tester)async{
    final fixture=_Fixture();
    fixture.vault.seedCatalogue(['Notes/Technical/Existing.md']);
    await tester.pumpWidget(fixture.app());
    await tester.tap(find.text('Capture'));await tester.pumpAndSettle();
    await tester.tap(find.text('Папка заметки'));await tester.pumpAndSettle();
    await tester.tap(find.text('Notes/Technical'));await tester.pumpAndSettle();
    fixture.vault.seedCatalogue([]);
    await tester.pumpAndSettle();
    final submit=find.widgetWithText(FilledButton,'Сохранить');
    await tester.ensureVisible(submit);await tester.tap(submit);await tester.pumpAndSettle();
    expect(fixture.vault.files,isEmpty);
    expect(find.textContaining('Выбранная папка больше недоступна'),findsOneWidget);
    expect(find.text('External body'),findsOneWidget);
    await tester.tap(find.text('Папка заметки'));await tester.pumpAndSettle();
    await tester.tap(find.text('Входящие').last);await tester.pumpAndSettle();
    await tester.ensureVisible(submit);await tester.tap(submit);await tester.pumpAndSettle();
    expect(fixture.vault.files.keys.single,startsWith('Входящие/'));
    expect(fixture.handled,isTrue);
    expect(tester.takeException(),isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });


  testWidgets('quick capture returns after durable local save without awaiting derived sync hooks',(tester)async{
    final fixture=_Fixture();
    final gate=Completer<void>();
    fixture.sync.onVaultChanged=()=>gate.future;
    await tester.pumpWidget(fixture.app());
    await tester.tap(find.text('Capture'));await tester.pumpAndSettle();
    final submit=find.widgetWithText(FilledButton,'Сохранить');
    await tester.ensureVisible(submit);await tester.tap(submit);
    for(var i=0;i<8;i++){await tester.pump(const Duration(milliseconds:100));}
    final handledBeforeNetwork=fixture.handled;
    final savedBeforeNetwork=fixture.vault.files.length;
    gate.complete();
    await tester.pumpAndSettle();
    expect(savedBeforeNetwork,1);
    expect(handledBeforeNetwork,isTrue);
    expect(fixture.handled,isTrue);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('same profile with replaced store cannot receive an old quick capture',(tester)async{
    final fixture=_Fixture();
    await tester.pumpWidget(fixture.app());
    await tester.tap(find.text('Capture'));await tester.pumpAndSettle();
    fixture.vault.replaceStore();
    await tester.pumpAndSettle();
    final submit=find.widgetWithText(FilledButton,'Сохранить');
    if(submit.evaluate().isNotEmpty){
      await tester.ensureVisible(submit);await tester.tap(submit);await tester.pumpAndSettle();
    }
    expect(fixture.vault.files,isEmpty);
    expect(fixture.handled,isFalse);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('quick note collision at creation preserves the other note and retries a unique path',(tester)async{
    final fixture=_Fixture();fixture.vault.raceNextCreate=true;
    await tester.pumpWidget(fixture.app());
    await tester.tap(find.text('Capture'));await tester.pumpAndSettle();
    final submit=find.widgetWithText(FilledButton,'Сохранить');
    await tester.ensureVisible(submit);await tester.tap(submit);await tester.pumpAndSettle();
    expect(fixture.handled,isTrue);
    expect(fixture.vault.files.length,2);
    expect(fixture.vault.files.values.any((doc)=>doc.text=='Another note'),isTrue);
    expect(fixture.vault.files.values.any((doc)=>doc.text.contains('External body')),isTrue);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('desktop QR paste closes without disposed text controller',(tester)async{
    final fixture=_Fixture();
    await tester.pumpWidget(fixture.qrApp());
    await tester.tap(find.text('QR'));await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField),'https://example.invalid');
    await tester.tap(find.text('Открыть'));await tester.pumpAndSettle();
    expect(find.textContaining('не поддерживаемая локальная QR-метка'),findsOneWidget);
    expect(tester.takeException(),isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('shared note opens editable preview and saves locally offline', (
    tester,
  ) async {
    final fixture = _Fixture();
    await tester.binding.setSurfaceSize(const Size(400, 720));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(fixture.app());
    await tester.tap(find.text('Capture'));
    await tester.pumpAndSettle();

    expect(find.text('Быстрая заметка'), findsOneWidget);
    expect(
      find.widgetWithText(TextFormField, 'Shared subject'),
      findsOneWidget,
    );
    expect(find.widgetWithText(TextFormField, 'External body'), findsOneWidget);
    expect(fixture.vault.files, isEmpty);
    await tester.enterText(
      find.widgetWithText(TextFormField, 'External body'),
      'Edited offline body',
    );
    final submit = find.widgetWithText(FilledButton, 'Сохранить');
    await tester.ensureVisible(submit);
    await tester.tap(submit);
    await tester.pumpAndSettle();

    expect(fixture.handled, isTrue);
    final file = fixture.vault.files.values.single;
    expect(file.path.startsWith('Входящие/'), isTrue);
    expect(file.text.contains('Edited offline body'), isTrue);
    expect(file.text.contains('capture_source: "android-share"'), isTrue);
    // Dispose providers before the SyncController's operation-notice timer.
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'locking the session defers capture and removes private draft UI',
    (tester) async {
      final fixture = _Fixture();
      await tester.pumpWidget(fixture.app());
      await tester.tap(find.text('Capture'));
      await tester.pumpAndSettle();
      fixture.session.lock();
      await tester.pumpAndSettle();

      expect(fixture.handled, isFalse);
      expect(find.text('External body'), findsNothing);
      expect(fixture.vault.files, isEmpty);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}

class _Fixture {
  _Fixture() {
    final credentials = CredentialStore();
    session =
        SessionController(
            credentials: credentials,
            vault: vault,
            sync: sync,
            settings: SettingsController(credentials, vault),
            reports: ReportController(vault),
          )
          ..initialized = true
          ..activeProfileId = 'test'
          ..webDavProfiles = [
            WebDavProfile(
              id: 'test',
              name: 'Test',
              baseUrl: Uri.parse('https://example.test/vault/'),
              username: 'test',
              password: 'test',
            ),
          ];
    // Exercise the real offline save path without generating periodic reports.
    sync.onVaultChanged = null;
  }

  final vault = _MemoryVault();
  late final sync = SyncController(vault);
  late final SessionController session;
  bool? handled;

  Widget qrApp()=>ProviderScope(overrides:[
    vaultControllerProvider.overrideWith((ref)=>vault),
    syncControllerProvider.overrideWith((ref)=>sync),
    sessionControllerProvider.overrideWith((ref)=>session),
  ],child:MaterialApp(home:Consumer(builder:(context,ref,_)=>Scaffold(
    body:TextButton(onPressed:()=>openQrScanner(context,ref,QuickCaptureBridge()),child:const Text('QR')),
  ))));

  Widget app({bool shared=true}) => ProviderScope(
    overrides: [
      vaultControllerProvider.overrideWith((ref) => vault),
      syncControllerProvider.overrideWith((ref) => sync),
      sessionControllerProvider.overrideWith((ref) => session),
    ],
    child: MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              handled = await showQuickNote(
                context,
                initialTitle: 'Shared subject',
                initialText: 'External body',
                shared: shared,
              );
            },
            child: const Text('Capture'),
          ),
        ),
      ),
    ),
  );
}

class _MemoryVault extends VaultController {
  _MemoryVault(){ready=true;store=EncryptedObjectStore();}
  bool raceNextCreate=false;
  void replaceStore(){store=EncryptedObjectStore();notifyListeners();}
  void seedCatalogue(List<String> paths){
    index.rebuild(paths.map((path)=>VaultDocument(path:path,bytes:parser.encode('# Existing'),modifiedAt:DateTime(2026))));
    notifyListeners();
  }
  final files = <String, VaultDocument>{};
  final templateFiles=<String,VaultDocument>{};
  void seedTemplates(Map<String,String> sources){
    templateFiles.clear();
    for(final entry in sources.entries){
      templateFiles[entry.key]=VaultDocument(path:entry.key,bytes:parser.encode(entry.value),modifiedAt:DateTime(2026));
    }
    index.rebuild(templateFiles.values);notifyListeners();
  }

  VoidCallback? beforeRead;
  @override
  Future<VaultDocument?> read(String path) async {
    final callback=beforeRead;beforeRead=null;callback?.call();
    return files[path]??templateFiles[path];
  }

  @override
  Future<void> saveLocal(String path, String source) async {
    if(raceNextCreate){
      raceNextCreate=false;
      files[path]=VaultDocument(path:path,bytes:parser.encode('Another note'),modifiedAt:DateTime(2026,12,23));
    }
    files[path] = VaultDocument(
      path: path,
      bytes: parser.encode(source),
      modifiedAt: DateTime(2026, 12, 23),
    );
  }
  @override
  Future<String> saveLocalIfUnchanged(String path,String source,{
    required String? expectedHash,required EncryptedObjectStore expectedStore,
  })async{
    if(!identical(store,expectedStore))throw StateError('Switched');
    if(raceNextCreate){
      raceNextCreate=false;
      files[path]=VaultDocument(path:path,bytes:parser.encode('Another note'),modifiedAt:DateTime(2026,12,23));
    }
    if(files.containsKey(path))throw const NoteRevisionChanged();
    await saveLocal(path,source);
    return 'saved-hash';
  }

}
