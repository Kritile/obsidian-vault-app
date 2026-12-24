import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pavel_vault/src/app/providers.dart';
import 'package:pavel_vault/src/app/session_controller.dart';
import 'package:pavel_vault/src/app/sync_controller.dart';
import 'package:pavel_vault/src/app/report_controller.dart';
import 'package:pavel_vault/src/app/settings_controller.dart';
import 'package:pavel_vault/src/core/crypto/credential_store.dart';
import 'package:pavel_vault/src/core/crypto/encrypted_object_store.dart';
import 'package:pavel_vault/src/app/vault_controller.dart';
import 'package:pavel_vault/src/core/vault/life_hub.dart';
import 'package:pavel_vault/src/core/vault/reading_progress.dart';
import 'package:pavel_vault/src/core/vault/vault_models.dart';
import 'package:pavel_vault/src/features/life_hub/book_progress_dialog.dart';
import 'package:pavel_vault/src/features/life_hub/collections_hub_screen.dart';

class _BookVault extends VaultController {
  final files=<String,VaultDocument>{};
  @override
  Future<VaultDocument?> read(String path) async=>files[path];
}
class _BookSync extends SyncController {
  _BookSync(super.vault);
  final writes=<String,String>{};
  @override
  Future<void> saveNote(String path,String source) async {writes[path]=source;}
}

void main() {
  testWidgets('saving progress writes one factual journal note, never source book, and refuses stale profile', (tester) async {
    final vault=_BookVault()..ready=true..store=EncryptedObjectStore();
    const target='Areas/Книги/Book.md';
    final doc=VaultDocument(path:target,bytes:vault.parser.encode('---\nstatus: reading\n---\n# Book'),modifiedAt:DateTime.now());
    vault.files[target]=doc;
    final note=vault.parser.parse(doc);
    final credential=CredentialStore();
    final sync=_BookSync(vault);
    final session=SessionController(credentials:credential,vault:vault,sync:sync,
      settings:SettingsController(credential,vault),reports:ReportController(vault))
      ..activeProfileId=localWorkspaceId;
    await tester.pumpWidget(ProviderScope(overrides:[
      vaultControllerProvider.overrideWith((ref)=>vault),
      syncControllerProvider.overrideWith((ref)=>sync),
      sessionControllerProvider.overrideWith((ref)=>session),
    ],child:MaterialApp(home:Consumer(builder:(context,ref,_)=>Scaffold(
      body:FilledButton(onPressed:()=>showBookProgress(context,ref,note,null),child:const Text('Прогресс')),
    )))));
    Future<void> fill() async {
      await tester.tap(find.text('Прогресс'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byWidgetPredicate((w)=>w is TextField && w.decoration?.labelText=='Текущая страница'),'200');
      await tester.enterText(find.byWidgetPredicate((w)=>w is TextField && w.decoration?.labelText=='Всего страниц (необязательно)'),'200');
      await tester.pumpAndSettle();
    }
    await fill();
    await tester.tap(find.text('Записать прогресс'));
    await tester.pumpAndSettle();
    final saved=sync.writes.entries.single;
    expect(saved.key,startsWith('$actionJournalFolder/'));
    final progress=parseReadingProgress(vault.parser.parse(VaultDocument(path:saved.key,
      bytes:vault.parser.encode(saved.value),modifiedAt:DateTime.now())))!;
    expect(progress.targetPath,target);
    expect(progress.currentPage,200);
    expect(progress.totalPages,200);
    expect(vault.files[target]?.text,doc.text);
    expect(saved.value,isNot(contains('Прочитал')));
    expect(sync.writes.containsKey(target),isFalse);
    sync.writes.clear();
    await fill();
    session.activeProfileId='another-profile';
    await tester.tap(find.text('Записать прогресс'));
    await tester.pumpAndSettle();
    expect(sync.writes,isEmpty);
    expect(tester.takeException(),isNull);
  });

  testWidgets('book card displays factual latest page progress and quick action on narrow screen', (tester) async {
    final vault=VaultController();
    final now=DateTime.now();
    const target='Areas/Книги/Book.md';
    VaultDocument doc(String path,String source)=>VaultDocument(path:path,bytes:vault.parser.encode(source),modifiedAt:now);
    vault.index.rebuild([
      doc(target,'---\nauthor: Test\nstatus: reading\n---\n# Book'),
      doc('$actionJournalFolder/progress.md',lifeMarkdown({
        'type':'vault-action','section':'books','action':readingProgressAction,
        'target_path':target,'target_title':'Book','day':lifeDay(now),
        'occurred_at':lifeLocalTime(now),'created':now.toUtc().toIso8601String(),
        'current_page':42,'total_pages':200,
      },readingProgressAction)),
    ]);
    await tester.binding.setSurfaceSize(const Size(240,720));
    addTearDown(()=>tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(ProviderScope(overrides:[
      vaultControllerProvider.overrideWith((ref)=>vault),
    ],child:MaterialApp(home:LifeSectionScreen(section:lifeSections.firstWhere((s)=>s.key=='books')))));
    await tester.pumpAndSettle();
    expect(find.text('Стр. 42 / 200'),findsOneWidget);
    expect(find.byWidgetPredicate((w)=>w is LinearProgressIndicator && w.value==0.21),findsOneWidget);
    expect(find.text('Страницы'),findsOneWidget);
    expect(tester.takeException(),isNull);
  });

  testWidgets('page form rejects impossible total and allows known current page without total', (tester) async {
    final vault=VaultController();
    final note=vault.parser.parse(VaultDocument(path:'Areas/Книги/Book.md',
      bytes:vault.parser.encode('# Book'),modifiedAt:DateTime.now()));
    BookProgressDraft? result;
    await tester.binding.setSurfaceSize(const Size(240,720));
    addTearDown(()=>tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MaterialApp(home:Scaffold(body:Builder(builder:(context)=>
      FilledButton(onPressed:() async {result=await showDialog<BookProgressDraft>(context:context,
        builder:(_)=>BookProgressEditor(note:note));},child:const Text('Открыть')),
    ))));
    await tester.tap(find.text('Открыть'));
    await tester.pumpAndSettle();
    final current=find.byWidgetPredicate((w)=>w is TextField && w.decoration?.labelText=='Текущая страница');
    final total=find.byWidgetPredicate((w)=>w is TextField && w.decoration?.labelText=='Всего страниц (необязательно)');
    await tester.enterText(current,'42');
    await tester.enterText(total,'20');
    await tester.tap(find.text('Записать прогресс'));
    await tester.pumpAndSettle();
    expect(result,isNull);
    expect(find.textContaining('Страница не может быть больше'),findsOneWidget);
    await tester.enterText(total,'');
    await tester.tap(find.text('Записать прогресс'));
    await tester.pumpAndSettle();
    expect(result?.currentPage,42);
    expect(result?.totalPages,isNull);
    expect(tester.takeException(),isNull);
  });
}
