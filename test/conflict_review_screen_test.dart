import 'dart:convert';
import 'dart:typed_data';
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
import 'package:pavel_vault/src/core/sync/sync_models.dart';
import 'package:pavel_vault/src/core/vault/life_hub.dart';
import 'package:pavel_vault/src/features/sync/sync_screen.dart';

Uint8List bytes(String value)=>Uint8List.fromList(utf8.encode(value));
Future<void> showConflict(WidgetTester tester, SyncConflict conflict) async {
  final vault=VaultController();
  final credential=CredentialStore();
  final sync=SyncController(vault)..conflicts=[conflict];
  final session=SessionController(credentials:credential,vault:vault,sync:sync,
    settings:SettingsController(credential,vault),reports:ReportController(vault));
  await tester.binding.setSurfaceSize(const Size(240,720));
  addTearDown(()=>tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(ProviderScope(overrides:[
    syncControllerProvider.overrideWith((ref)=>sync),
    sessionControllerProvider.overrideWith((ref)=>session),
  ],child:const MaterialApp(home:SyncScreen())));
  await tester.scrollUntilVisible(find.text('Сравнить').hitTestable(),150);
  await tester.pumpAndSettle();
  await tester.ensureVisible(find.text('Сравнить'));
  await tester.pumpAndSettle();
  expect(find.text('Сравнить').hitTestable(), findsOneWidget);
  await tester.tap(find.text('Сравнить'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('a deleted remote file is clearly distinguished from empty content', (tester) async {
    await showConflict(tester,SyncConflict(path:'Note.md',
      local:bytes('Local'),remote:Uint8List(0),base:bytes('Base'),remoteMissing:true));
    expect(find.textContaining('Файл отсутствует на сервере'),findsOneWidget);
    expect(find.text('Принять удаление'),findsOneWidget);
    expect(find.text('Восстановить на сервере'),findsOneWidget);
    expect(find.text('Сохранить итог'),findsNothing);
    expect(tester.takeException(),isNull);
  });

  testWidgets('binary conflict exposes only byte-preserving resolution options', (tester) async {
    await showConflict(tester,SyncConflict(path:'Attachments/photo.png',
      local:Uint8List.fromList([0xff,1]),remote:Uint8List.fromList([0,2,3]),base:null));
    expect(find.textContaining('Двоичный файл'),findsOneWidget);
    expect(find.text('Сохранить итог'),findsNothing);
    expect(find.text('Локальная'),findsOneWidget);
    expect(find.text('Серверная'),findsOneWidget);
    expect(tester.takeException(),isNull);
  });

  testWidgets('append-only care merge is a suggestion, not an automatic write', (tester) async {
    const base='# Care\n\n| Дата | Особь | Событие | Результат | Комментарий |\n| --- | --- | --- | --- | --- |\n';
    final local=appendCareJournal(base,path:'Areas/Паукообразные/Животные/A.md',id:'A',action:'Наблюдение',
      at:DateTime(2026,12,24,10),comment:'local');
    final remote=appendCareJournal(base,path:'Areas/Паукообразные/Животные/B.md',id:'B',action:'Вода проверена',
      at:DateTime(2026,12,24,11),comment:'remote');
    await showConflict(tester,SyncConflict(path:careJournalPath,
      local:bytes(local),remote:bytes(remote),base:bytes(base)));
    expect(find.textContaining('Объединены только новые строки'),findsOneWidget);
    final editor=find.byWidgetPredicate((w)=>w is TextField && w.decoration?.labelText=='Итоговая версия');
    final value=tester.widget<TextField>(editor).controller!.text;
    expect(readCareJournal(value).map((e)=>e.detail).toSet(),{'local','remote'});
    expect(find.text('Сохранить итог'),findsOneWidget);
    expect(tester.takeException(),isNull);
  });
}
