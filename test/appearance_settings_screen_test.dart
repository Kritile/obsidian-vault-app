import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pavel_vault/src/app/providers.dart';
import 'package:pavel_vault/src/app/pavel_vault_app.dart';
import 'package:pavel_vault/src/features/life_hub/life_log_screen.dart';
import 'package:pavel_vault/src/app/report_controller.dart';
import 'package:pavel_vault/src/app/session_controller.dart';
import 'package:pavel_vault/src/app/settings_controller.dart';
import 'package:pavel_vault/src/app/sync_controller.dart';
import 'package:pavel_vault/src/app/vault_controller.dart';
import 'package:pavel_vault/src/core/cache/storage_models.dart';
import 'package:pavel_vault/src/core/crypto/credential_store.dart';
import 'package:pavel_vault/src/features/settings/settings_screen.dart';

void main(){
  testWidgets('appearance controls fit a narrow device and save selected local preferences',(tester)async{
    FlutterSecureStorage.setMockInitialValues({});
    final store=CredentialStore(),vault=VaultController();
    final settings=SettingsController(store,vault);
    final sync=SyncController(vault);
    final session=SessionController(credentials:store,vault:vault,sync:sync,settings:settings,reports:ReportController(vault))
      ..activeProfileId=localWorkspaceId;
    await tester.binding.setSurfaceSize(const Size(240,800));
    addTearDown(()=>tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(ProviderScope(overrides:[
      vaultControllerProvider.overrideWith((ref)=>vault),
      settingsControllerProvider.overrideWith((ref)=>settings),
      syncControllerProvider.overrideWith((ref)=>sync),
      sessionControllerProvider.overrideWith((ref)=>session),
    ],child:const MaterialApp(home:SettingsScreen())));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Разделы настроек'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Оформление').last);
    await tester.pumpAndSettle();
    final dark=find.widgetWithText(ChoiceChip,'Тёмная');
    await tester.scrollUntilVisible(dark,180,scrollable:find.byType(Scrollable).first);
    await tester.ensureVisible(dark);await tester.pumpAndSettle();
    await tester.tap(dark);await tester.pumpAndSettle();
    expect(settings.appTheme,AppThemePreference.dark);
    final emerald=find.widgetWithText(ChoiceChip,'Изумруд');
    await tester.scrollUntilVisible(emerald,100,scrollable:find.byType(Scrollable).first);
    await tester.ensureVisible(emerald);await tester.pumpAndSettle();
    await tester.tap(emerald);await tester.pumpAndSettle();
    expect(settings.appAccent,AppAccentPreference.emerald);
    expect(tester.widget<ChoiceChip>(emerald).selected,isTrue);
    final typewriter=find.widgetWithText(ChoiceChip,'Typewriter');
    await tester.scrollUntilVisible(typewriter,100,scrollable:find.byType(Scrollable).first);
    await tester.ensureVisible(typewriter);await tester.pumpAndSettle();
    await tester.tap(typewriter);await tester.pumpAndSettle();
    expect(settings.appAccent,AppAccentPreference.typewriter);
    expect(await store.readAppAccent(),AppAccentPreference.typewriter);
    expect(tester.takeException(),isNull);
  });

  testWidgets('application controls use restrained elevation for readable Typewriter surfaces',(tester)async{
    FlutterSecureStorage.setMockInitialValues({});
    final store=CredentialStore(),vault=VaultController();
    final settings=SettingsController(store,vault)
      ..appTheme=AppThemePreference.light..appAccent=AppAccentPreference.typewriter;
    final sync=SyncController(vault);
    final reports=ReportController(vault);
    final session=SessionController(credentials:store,vault:vault,sync:sync,settings:settings,reports:reports)
      ..activeProfileId=localWorkspaceId..initialized=true;
    await tester.pumpWidget(ProviderScope(overrides:[
      vaultControllerProvider.overrideWith((ref)=>vault),
      settingsControllerProvider.overrideWith((ref)=>settings),
      syncControllerProvider.overrideWith((ref)=>sync),
      sessionControllerProvider.overrideWith((ref)=>session),
      reportControllerProvider.overrideWith((ref)=>reports),
    ],child:const PavelVaultApp()));
    await tester.pumpAndSettle();
    final theme=Theme.of(tester.element(find.byType(LifeLogScreen)));
    expect(theme.searchBarTheme.elevation?.resolve({}),0);
    final shape=theme.searchBarTheme.shape?.resolve({}) as RoundedRectangleBorder;
    expect(shape.borderRadius,BorderRadius.circular(14));
    expect(theme.floatingActionButtonTheme.elevation,0);
    expect(theme.floatingActionButtonTheme.shape,isA<RoundedRectangleBorder>());
    expect(tester.takeException(),isNull);
  });
}
