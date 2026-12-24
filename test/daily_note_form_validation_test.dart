import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:pavel_vault/src/app/providers.dart';
import 'package:pavel_vault/src/app/vault_controller.dart';
import 'package:pavel_vault/src/features/daily/create_daily_note_screen.dart';

void main(){
  setUpAll(()=>initializeDateFormatting('ru'));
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
