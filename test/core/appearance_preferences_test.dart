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
  test('unknown appearance values fall back without resetting other settings',()async{
    FlutterSecureStorage.setMockInitialValues({'settings.appTheme':'future',
      'settings.appAccent':'future','settings.attachmentFolder':'Media'});
    final store=CredentialStore();
    expect(await store.readAppTheme(),AppThemePreference.system);
    expect(await store.readAppAccent(),AppAccentPreference.original);
    expect(await store.readAttachmentFolder(),'Media');
  });
}
