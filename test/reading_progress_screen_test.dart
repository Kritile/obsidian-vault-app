import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pavel_vault/src/app/providers.dart';
import 'package:pavel_vault/src/app/vault_controller.dart';
import 'package:pavel_vault/src/core/vault/life_hub.dart';
import 'package:pavel_vault/src/core/vault/reading_progress.dart';
import 'package:pavel_vault/src/core/vault/vault_models.dart';
import 'package:pavel_vault/src/features/life_hub/book_progress_dialog.dart';
import 'package:pavel_vault/src/features/life_hub/collections_hub_screen.dart';

void main() {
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
