import 'package:flutter/material.dart';
import 'package:pavel_vault/src/app/settings_controller.dart';
import 'package:pavel_vault/src/app/vault_controller.dart';
import 'package:pavel_vault/src/shared/app_appearance.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pavel_vault/src/core/cache/storage_models.dart';
import 'package:pavel_vault/src/core/crypto/credential_store.dart';

void main(){
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(()=>FlutterSecureStorage.setMockInitialValues({}));

  test('appearance preferences default to current theme and accent',()async{
    final store=CredentialStore();
    expect(await store.readAppTheme(),AppThemePreference.system);
    expect(await store.readAppAccent(),AppAccentPreference.original);
  });
  test('appearance persists locally after reopening credential store',()async{
    final store=CredentialStore();
    await store.saveAppTheme(AppThemePreference.dark);
    await store.saveAppAccent(AppAccentPreference.emerald);
    final reopened=CredentialStore();
    expect(await reopened.readAppTheme(),AppThemePreference.dark);
    expect(await reopened.readAppAccent(),AppAccentPreference.emerald);
  });
  test('settings controller restores selections and serializes rapid changes',()async{
    final store=CredentialStore();
    final settings=SettingsController(store,VaultController());
    await settings.initialize();
    await Future.wait([settings.setAppTheme(AppThemePreference.dark),
      settings.setAppTheme(AppThemePreference.light),settings.setAppAccent(AppAccentPreference.warm)]);
    expect(settings.appTheme,AppThemePreference.light);
    final restored=SettingsController(CredentialStore(),VaultController());
    await restored.initialize();
    expect(restored.appTheme,AppThemePreference.light);
    expect(restored.appAccent,AppAccentPreference.warm);
    expect(appThemeMode(restored.appTheme),ThemeMode.light);
    expect(appAccentColor(AppAccentPreference.original),const Color(0xff6d5dfc));
    settings.dispose();restored.dispose();
  });
  test('unknown appearance values fall back without resetting other settings',()async{
    FlutterSecureStorage.setMockInitialValues({'settings.appTheme':'future',
      'settings.appAccent':'future','settings.attachmentFolder':'Media'});
    final store=CredentialStore();
    expect(await store.readAppTheme(),AppThemePreference.system);
    expect(await store.readAppAccent(),AppAccentPreference.original);
    expect(await store.readAttachmentFolder(),'Media');
  });
}
