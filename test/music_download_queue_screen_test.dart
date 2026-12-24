import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pavel_vault/src/app/providers.dart';
import 'package:pavel_vault/src/app/vault_controller.dart';
import 'package:pavel_vault/src/core/vault/life_hub.dart';
import 'package:pavel_vault/src/core/vault/vault_models.dart';
import 'package:pavel_vault/src/features/life_hub/music_library_screen.dart';

void main() {
  testWidgets('pending queue is accessible and excludes downloaded music', (tester) async {
    final vault=VaultController();
    VaultDocument track(String id,String title,bool downloaded) => VaultDocument(
      path:'$musicFolder/Треки/$id.md',
      bytes:vault.parser.encode(lifeMarkdown({'type':'music-track','track_id':id,'title':title,
        'artist':'Artist','album':'Album','downloaded':downloaded},title)),
      modifiedAt:DateTime(2026,12,24),
    );
    vault.index.rebuild([track('p','Pending',false),track('d','Downloaded',true)]);
    await tester.binding.setSurfaceSize(const Size(240,720));
    addTearDown(()=>tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(ProviderScope(overrides:[
      vaultControllerProvider.overrideWith((ref)=>vault),
    ],child:const MaterialApp(home:MusicLibraryScreen())));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Список к загрузке'));
    await tester.pumpAndSettle();
    final dialog=find.byType(AlertDialog);
    expect(dialog,findsOneWidget);
    expect(find.descendant(of:dialog,matching:find.text('Artist — Pending · Album')),findsOneWidget);
    expect(find.descendant(of:dialog,matching:find.textContaining('Downloaded')),findsNothing);
    expect(find.text('Скопировать список'),findsOneWidget);
    expect(tester.takeException(),isNull);
  });
}
