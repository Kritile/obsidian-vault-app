import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';
import 'package:pavel_vault/src/app/providers.dart';
import 'package:pavel_vault/src/app/report_controller.dart';
import 'package:pavel_vault/src/app/session_controller.dart';
import 'package:pavel_vault/src/app/settings_controller.dart';
import 'package:pavel_vault/src/app/sync_controller.dart';
import 'package:pavel_vault/src/core/crypto/credential_store.dart';
import 'package:pavel_vault/src/core/crypto/encrypted_object_store.dart';
import 'package:pavel_vault/src/core/vault/vault_models.dart';
import 'package:pavel_vault/src/features/daily/daily_screen.dart';
import 'package:pavel_vault/src/app/vault_controller.dart';
import 'package:pavel_vault/src/features/daily/create_daily_note_screen.dart';

class _ToggleVault extends VaultController{
  void put(String path,String source){
    final doc=VaultDocument(path:path,bytes:parser.encode(source),modifiedAt:DateTime.now(),contentHash:'revision');
    index.rebuild([...index.documents.where((d)=>d.path!=path),doc]);notifyListeners();
  }
  @override Future<VaultDocument?> read(String path)async=>index.documentAt(path);
}
class _ToggleSync extends SyncController{
  _ToggleSync(this.source):super(source);
  final _ToggleVault source;
  int writes=0;
  @override Future<String> saveEditedNoteQueued(String path,String content,{
    required String expectedHash,required EncryptedObjectStore expectedStore})async{
    if(!identical(expectedStore,source.store)||expectedHash!='revision')throw StateError('Stale');
    writes++;source.put(path,content);return 'revision';
  }
}
void main(){
  setUpAll(()=>initializeDateFormatting('ru'));
  testWidgets('native tomorrow checklist toggles an actual task locally and preserves all other Markdown',(tester)async{
    await tester.binding.setSurfaceSize(const Size(240,800));
    addTearDown(()=>tester.binding.setSurfaceSize(null));
    final now=DateTime.now(),vault=_ToggleVault()..ready=true..store=EncryptedObjectStore();
    final path='Daily/${DateFormat('dd MMMM yyyy','en').format(now)}.md';
    final source='---\ncreated: ${DateFormat('yyyy-MM-dd').format(now)}\n---\n# Day\n\n### Что нужно сделать завтра\n\n- [ ] First task\n- [x] Second task\n\n```md\n- [ ] Example\n```\n\n### Тренировки\nOther';
    vault.put(path,source);
    final credential=CredentialStore(),sync=_ToggleSync(vault);
    final session=SessionController(credentials:credential,vault:vault,sync:sync,
      settings:SettingsController(credential,vault),reports:ReportController(vault))
      ..activeProfileId=localWorkspaceId..initialized=true;
    await tester.pumpWidget(ProviderScope(overrides:[
      vaultControllerProvider.overrideWith((ref)=>vault),
      syncControllerProvider.overrideWith((ref)=>sync),
      sessionControllerProvider.overrideWith((ref)=>session),
    ],child:const MaterialApp(home:Scaffold(body:DailyScreen()))));
    await tester.pumpAndSettle();
    final first=find.widgetWithText(CheckboxListTile,'First task');
    for(var attempt=0;attempt<6&&first.hitTestable().evaluate().isEmpty;attempt++){
      await tester.drag(find.byType(ListView),const Offset(0,-260));await tester.pumpAndSettle();
    }
    expect(first.hitTestable(),findsOneWidget);
    expect(find.widgetWithText(CheckboxListTile,'Example'),findsNothing);
    expect(find.text('1 из 2 выполнено'),findsOneWidget);
    await tester.tap(first.hitTestable());await tester.pumpAndSettle();
    expect(vault.index.byPath(path)!.document.text,source.replaceFirst('- [ ] First task','- [x] First task'));
    expect(sync.writes,1);
    expect(tester.widget<CheckboxListTile>(first).value,isTrue);
    expect(find.text('2 из 2 выполнено'),findsOneWidget);
    expect(tester.takeException(),isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
  testWidgets('day screen edits existing factual metrics and distinguishes zero from missing on Fold',(tester)async{
    await tester.binding.setSurfaceSize(const Size(240,800));
    addTearDown(()=>tester.binding.setSurfaceSize(null));
    final now=DateTime.now(),vault=VaultController()..ready=true..store=EncryptedObjectStore();
    final path='Daily/${DateFormat('dd MMMM yyyy','en').format(now)}.md';
    final source='---\ncreated: ${DateFormat('yyyy-MM-dd').format(now)}\nstep: 0\nsleep: 7.5\ncalories:\n---\n# Day\n';
    final doc=VaultDocument(path:path,bytes:vault.parser.encode(source),modifiedAt:now);
    vault.index.rebuild([doc]);
    final credential=CredentialStore(),sync=SyncController(vault);
    final session=SessionController(credentials:credential,vault:vault,sync:sync,
      settings:SettingsController(credential,vault),reports:ReportController(vault))
      ..activeProfileId=localWorkspaceId..initialized=true;
    await tester.pumpWidget(ProviderScope(overrides:[
      vaultControllerProvider.overrideWith((ref)=>vault),
      syncControllerProvider.overrideWith((ref)=>sync),
      sessionControllerProvider.overrideWith((ref)=>session),
    ],child:const MaterialApp(home:Scaffold(body:DailyScreen()))));
    await tester.pumpAndSettle();
    expect(find.text('Показатели дня'),findsOneWidget);
    expect(find.text('0'),findsOneWidget);
    expect(find.text('—'),findsOneWidget);
    await tester.tap(find.byTooltip('Изменить показатели'));await tester.pumpAndSettle();
    final steps=find.widgetWithText(TextFormField,'Шаги');
    final sleep=find.widgetWithText(TextFormField,'Сон, часы');
    final calories=find.widgetWithText(TextFormField,'Калории');
    expect(tester.widget<TextFormField>(steps).controller!.text,'0');
    expect(tester.widget<TextFormField>(sleep).controller!.text,'7.5');
    expect(tester.widget<TextFormField>(calories).controller!.text,isEmpty);
    await tester.enterText(steps,'-1');
    await tester.tap(find.text('Сохранить показатели'));await tester.pumpAndSettle();
    expect(find.text('Введите неотрицательное целое число'),findsOneWidget);
    await tester.tap(find.text('Отмена'));await tester.pumpAndSettle();
    expect(vault.index.byPath(path)?.document.text,source);
    expect(tester.takeException(),isNull);
  });
  testWidgets('day work correction opens prefilled form and cancel leaves note unchanged',(tester)async{
    await tester.binding.setSurfaceSize(const Size(240,800));
    addTearDown(()=>tester.binding.setSurfaceSize(null));
    final now=DateTime.now(),vault=VaultController()..ready=true..store=EncryptedObjectStore();
    final path='Daily/${DateFormat('dd MMMM yyyy','en').format(now)}.md';
    final source='---\ncreated: ${DateFormat('yyyy-MM-dd').format(now)}\n---\n# Day\n\n### Что было сделано\n\n- Existing - 1.5ч - #Project\n';
    final doc=VaultDocument(path:path,bytes:vault.parser.encode(source),modifiedAt:now);
    vault.index.rebuild([doc]);
    final credential=CredentialStore(),sync=SyncController(vault);
    final session=SessionController(credentials:credential,vault:vault,sync:sync,
      settings:SettingsController(credential,vault),reports:ReportController(vault))
      ..activeProfileId=localWorkspaceId..initialized=true;
    await tester.pumpWidget(ProviderScope(overrides:[
      vaultControllerProvider.overrideWith((ref)=>vault),
      syncControllerProvider.overrideWith((ref)=>sync),
      sessionControllerProvider.overrideWith((ref)=>session),
    ],child:const MaterialApp(home:Scaffold(body:DailyScreen()))));
    await tester.pumpAndSettle();
    final edit=find.byWidgetPredicate((widget)=>widget is IconButton && widget.tooltip=='Изменить запись о работе');
    for(var attempt=0;attempt<6 && edit.hitTestable().evaluate().isEmpty;attempt++){
      await tester.drag(find.byType(ListView),const Offset(0,-260));
      await tester.pumpAndSettle();
    }
    expect(edit.hitTestable(),findsOneWidget);
    await tester.tap(edit.hitTestable());await tester.pumpAndSettle();
    expect(tester.widget<TextFormField>(find.widgetWithText(TextFormField,'Что сделано')).controller!.text,'Existing');
    expect(tester.widget<TextFormField>(find.widgetWithText(TextFormField,'Часы')).controller!.text,'1.5');
    expect(tester.widget<TextFormField>(find.widgetWithText(TextFormField,'Проекты через запятую')).controller!.text,'Project');
    await tester.tap(find.text('Отмена'));await tester.pumpAndSettle();
    expect(vault.index.byPath(path)?.document.text,source);
    expect(tester.takeException(),isNull);
  });
  testWidgets('day tomorrow plan opens the actual nested text on Fold and cancel leaves note unchanged',(tester)async{
    await tester.binding.setSurfaceSize(const Size(240,800));
    addTearDown(()=>tester.binding.setSurfaceSize(null));
    final now=DateTime.now(),vault=VaultController()..ready=true..store=EncryptedObjectStore();
    final path='Daily/${DateFormat('dd MMMM yyyy','en').format(now)}.md';
    final source='---\ncreated: ${DateFormat('yyyy-MM-dd').format(now)}\n---\n# Day\n\n### Что нужно сделать завтра\n\n- [ ] Existing plan\n#### Details\nKeep\n\n### Тренировки\nOther';
    vault.index.rebuild([VaultDocument(path:path,bytes:vault.parser.encode(source),modifiedAt:now)]);
    final credential=CredentialStore(),sync=SyncController(vault);
    final session=SessionController(credentials:credential,vault:vault,sync:sync,
      settings:SettingsController(credential,vault),reports:ReportController(vault))
      ..activeProfileId=localWorkspaceId..initialized=true;
    await tester.pumpWidget(ProviderScope(overrides:[
      vaultControllerProvider.overrideWith((ref)=>vault),
      syncControllerProvider.overrideWith((ref)=>sync),
      sessionControllerProvider.overrideWith((ref)=>session),
    ],child:const MaterialApp(home:Scaffold(body:DailyScreen()))));
    await tester.pumpAndSettle();
    final edit=find.byWidgetPredicate((widget)=>widget is IconButton&&widget.tooltip=='Изменить планы на завтра');
    for(var attempt=0;attempt<6&&edit.hitTestable().evaluate().isEmpty;attempt++){
      await tester.drag(find.byType(ListView),const Offset(0,-260));await tester.pumpAndSettle();
    }
    expect(edit.hitTestable(),findsOneWidget);
    await tester.tap(edit.hitTestable());await tester.pumpAndSettle();
    final body=find.widgetWithText(TextFormField,'План на завтра');
    expect(tester.widget<TextFormField>(body).controller!.text,'- [ ] Existing plan\n#### Details\nKeep');
    await tester.enterText(body,'- [ ] Changed');
    await tester.tap(find.text('Отмена'));await tester.pumpAndSettle();
    expect(vault.index.byPath(path)?.document.text,source);
    expect(tester.takeException(),isNull);
  });
  testWidgets('daily plan form and source text disappear on session lock',(tester)async{
    final now=DateTime.now(),vault=VaultController()..ready=true..store=EncryptedObjectStore();
    final path='Daily/${DateFormat('dd MMMM yyyy','en').format(now)}.md';
    final source='---\ncreated: ${DateFormat('yyyy-MM-dd').format(now)}\n---\n# Day\n\n### Что нужно сделать завтра\n\nSynthetic private plan\n';
    vault.index.rebuild([VaultDocument(path:path,bytes:vault.parser.encode(source),modifiedAt:now)]);
    final credential=CredentialStore(),sync=SyncController(vault);
    final session=SessionController(credentials:credential,vault:vault,sync:sync,
      settings:SettingsController(credential,vault),reports:ReportController(vault))
      ..activeProfileId=localWorkspaceId..initialized=true;
    await tester.binding.setSurfaceSize(const Size(400,800));
    addTearDown(()=>tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(ProviderScope(overrides:[
      vaultControllerProvider.overrideWith((ref)=>vault),
      syncControllerProvider.overrideWith((ref)=>sync),
      sessionControllerProvider.overrideWith((ref)=>session),
    ],child:const MaterialApp(home:Scaffold(body:DailyScreen()))));
    await tester.pumpAndSettle();
    final edit=find.byWidgetPredicate((widget)=>widget is IconButton&&widget.tooltip=='Изменить планы на завтра');
    for(var attempt=0;attempt<6&&edit.hitTestable().evaluate().isEmpty;attempt++){
      await tester.drag(find.byType(ListView),const Offset(0,-260));await tester.pumpAndSettle();
    }
    await tester.tap(edit.hitTestable());await tester.pumpAndSettle();
    expect(find.text('Сохранить планы'),findsOneWidget);
    session.lock();await tester.pumpAndSettle();
    expect(find.text('Сохранить планы'),findsNothing);
    expect(find.text('Synthetic private plan'),findsNothing);
    expect(find.text('Хранилище закрыто'),findsOneWidget);
    expect(tester.takeException(),isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
  testWidgets('daily note form explains local-first saving and rejects negative steps offscreen',(tester)async{
    await tester.binding.setSurfaceSize(const Size(240,600));
    addTearDown(()=>tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(ProviderScope(overrides:[
      vaultControllerProvider.overrideWith((ref)=>VaultController()),
    ],child:MaterialApp(home:CreateDailyNoteScreen(date:DateTime(2026,12,24)))));
    await tester.pumpAndSettle();
    expect(find.textContaining('Сохраняется локально'),findsOneWidget);
    final steps=find.widgetWithText(TextFormField,'Шаги');
    await tester.ensureVisible(steps);await tester.enterText(steps,'-1');
    final save=find.widgetWithText(FilledButton,'Создать заметку');
    await tester.ensureVisible(save);await tester.pumpAndSettle();
    await tester.tap(save);await tester.pumpAndSettle();
    expect(find.text('Введите целое число'),findsOneWidget);
    expect(tester.takeException(),isNull);
  });
}
