import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pavel_vault/src/app/providers.dart';
import 'package:pavel_vault/src/app/report_controller.dart';
import 'package:pavel_vault/src/app/session_controller.dart';
import 'package:pavel_vault/src/app/settings_controller.dart';
import 'package:pavel_vault/src/app/sync_controller.dart';
import 'package:pavel_vault/src/app/vault_controller.dart';
import 'package:pavel_vault/src/core/crypto/credential_store.dart';
import 'package:pavel_vault/src/features/settings/settings_screen.dart';

void main(){
  testWidgets('optional Android screen privacy reflects only acknowledged native state',(tester)async{
    debugDefaultTargetPlatformOverride=TargetPlatform.android;
    try {
    FlutterSecureStorage.setMockInitialValues({});
    var enabled=false,fail=false;
    const channel=MethodChannel('dev.pavelvault/privacy');
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel,(call)async{
      if(call.method=='getSecureWindow')return enabled;
      if(call.method=='setSecureWindow'){
        if(fail)throw PlatformException(code:'failed');
        enabled=(call.arguments as Map)['enabled'] as bool;return enabled;
      }
      return null;
    });
    addTearDown(()=>tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel,null));
    final credential=CredentialStore(),vault=VaultController();
    final settings=SettingsController(credential,vault);
    await settings.initialize();
    final sync=SyncController(vault);
    final session=SessionController(credentials:credential,vault:vault,sync:sync,settings:settings,reports:ReportController(vault))
      ..activeProfileId=localWorkspaceId;
    await tester.binding.setSurfaceSize(const Size(240,800));
    addTearDown(()=>tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(ProviderScope(overrides:[
      vaultControllerProvider.overrideWith((ref)=>vault),settingsControllerProvider.overrideWith((ref)=>settings),
      syncControllerProvider.overrideWith((ref)=>sync),sessionControllerProvider.overrideWith((ref)=>session),
    ],child:const MaterialApp(home:Scaffold(body:SettingsScreen()))));
    await tester.pumpAndSettle();
    final target=find.widgetWithText(SwitchListTile,'Защита снимков экрана');
    await tester.scrollUntilVisible(target,160,scrollable:find.byType(Scrollable).first);
    await tester.ensureVisible(target);await tester.pumpAndSettle();
    expect(tester.widget<SwitchListTile>(target).value,isFalse);
    await tester.tap(target);await tester.pumpAndSettle();
    expect(enabled,isTrue);
    expect(tester.widget<SwitchListTile>(target).value,isTrue);
    fail=true;
    await tester.ensureVisible(target);await tester.pumpAndSettle();
    await tester.tap(target);await tester.pumpAndSettle();
    expect(enabled,isTrue);
    expect(tester.widget<SwitchListTile>(target).value,isTrue);
    expect(find.textContaining('Не удалось изменить защиту'),findsOneWidget);
    expect(tester.takeException(),isNull);
    }finally{debugDefaultTargetPlatformOverride=null;}
  });
}
