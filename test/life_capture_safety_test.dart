import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pavel_vault/src/app/providers.dart';
import 'package:pavel_vault/src/app/session_controller.dart';
import 'package:pavel_vault/src/app/sync_controller.dart';
import 'package:pavel_vault/src/app/report_controller.dart';
import 'package:pavel_vault/src/app/settings_controller.dart';
import 'package:pavel_vault/src/app/vault_controller.dart';
import 'package:pavel_vault/src/core/crypto/credential_store.dart';
import 'package:pavel_vault/src/core/crypto/encrypted_object_store.dart';
import 'package:pavel_vault/src/features/life_hub/life_log_screen.dart';
import 'package:pavel_vault/src/core/vault/life_hub.dart';

class _Recorder extends SyncController {
  _Recorder(super.vault);
  final writes=<String,String>{};
  int unguarded=0;
  bool fail=false;
  @override
  Future<void> saveNote(String path,String source)async{unguarded++;writes[path]=source;}
  @override
  Future<String> saveNewNoteQueued(String path,String source,{required EncryptedObjectStore expectedStore})async{
    if(fail)throw StateError('Test write failure');
    writes[path]=source;return 'hash';
  }
}

void main(){
  testWidgets('life event uses exclusive original workspace and preserves form on error',(tester)async{
    final vault=VaultController()..ready=true..store=EncryptedObjectStore();
    final credentials=CredentialStore();
    final sync=_Recorder(vault);
    final session=SessionController(credentials:credentials,vault:vault,sync:sync,
      settings:SettingsController(credentials,vault),reports:ReportController(vault))
      ..activeProfileId=localWorkspaceId..initialized=true;
    await tester.binding.setSurfaceSize(const Size(320,800));
    addTearDown(()=>tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(ProviderScope(overrides:[
      vaultControllerProvider.overrideWith((ref)=>vault),syncControllerProvider.overrideWith((ref)=>sync),
      sessionControllerProvider.overrideWith((ref)=>session),
    ],child:MaterialApp(home:Consumer(builder:(context,ref,_)=>Scaffold(
      body:FilledButton(onPressed:()=>showLifeCapture(context,ref),child:const Text('Лог')),
    )))));
    Future<void> fill()async{
      await tester.tap(find.text('Лог'));await tester.pumpAndSettle();
      await tester.tap(find.text('Событие дня'));await tester.pumpAndSettle();
      await tester.enterText(find.byWidgetPredicate((w)=>w is TextField&&w.decoration?.labelText=='Название'),'Факт дня');
      await tester.enterText(find.byWidgetPredicate((w)=>w is TextField&&w.decoration?.labelText=='Подробности'),'подробность');
      await tester.pumpAndSettle();
    }
    await fill();
    expect(find.byKey(const ValueKey('life-event-date')),findsOneWidget);
    expect(find.byKey(const ValueKey('life-event-time')),findsOneWidget);
    await tester.ensureVisible(find.byKey(const ValueKey('life-event-time')));
    await tester.tap(find.byKey(const ValueKey('life-event-time')));
    await tester.pumpAndSettle();
    expect(find.byType(TimePickerDialog),findsOneWidget);
    Navigator.of(tester.element(find.byType(TimePickerDialog))).pop();
    await tester.pumpAndSettle();
    expect(find.text('Факт дня'),findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('life-event-now')));
    await tester.pumpAndSettle();
    sync.fail=true;
    await tester.tap(find.text('Сохранить'));await tester.pumpAndSettle();
    expect(sync.writes,isEmpty);
    expect(find.text('Факт дня'),findsOneWidget);
    expect(find.textContaining('Test write failure'),findsOneWidget);
    sync.fail=false;
    await tester.tap(find.text('Сохранить'));await tester.pumpAndSettle();
    expect(sync.unguarded,0);
    expect(sync.writes.keys.single,startsWith('$lifeEventsFolder/'));
    expect(sync.writes.values.single,contains('подробность'));
    sync.writes.clear();
    await fill();
    session.activeProfileId='another-profile';
    await tester.tap(find.text('Сохранить'));await tester.pumpAndSettle();
    expect(sync.writes,isEmpty);
    expect(find.text('Факт дня'),findsOneWidget);
    expect(tester.takeException(),isNull);
  });
}
