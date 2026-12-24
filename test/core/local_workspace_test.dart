import 'dart:io';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pavel_vault/src/app/report_controller.dart';
import 'package:pavel_vault/src/app/session_controller.dart';
import 'package:pavel_vault/src/app/settings_controller.dart';
import 'package:pavel_vault/src/app/sync_controller.dart';
import 'package:pavel_vault/src/app/vault_controller.dart';
import 'package:pavel_vault/src/core/crypto/credential_store.dart';
import 'package:pavel_vault/src/core/crypto/encrypted_object_store.dart';
import 'package:pavel_vault/src/core/sync/webdav_profile.dart';

class TestVault extends VaultController {
  TestVault(this.root);
  final Directory root;
  @override
  Future<void> initializeLocal({required int imageCacheLimitBytes}) =>
      initializeStoreForTesting(EncryptedObjectStore(rootDirectory: Directory('${root.path}/local')));
  @override
  Future<void> activateProfile(WebDavProfile profile, {required int imageCacheLimitBytes, bool migrateLegacy = false}) =>
      initializeStoreForTesting(EncryptedObjectStore(rootDirectory: Directory('${root.path}/remote-${profile.id}')));
}
class TestSync extends SyncController {
  TestSync(super.vault);
  int remoteSyncs=0;
  @override
  void configure(WebDavProfile? profile) { activeProfile=profile; }
  @override
  Future<void> close() async { activeProfile=null; }
  @override
  Future<void> synchronize() async { if(activeProfile!=null) remoteSyncs++; }
}
SessionController controller(CredentialStore credentials, TestVault vault, TestSync sync) =>
  SessionController(credentials:credentials,vault:vault,sync:sync,
      settings:SettingsController(credentials,vault),reports:ReportController(vault));

final remote=WebDavProfile(id:'remote-1',name:'Remote',baseUrl:Uri.parse('https://example.test/vault/'),
  username:'u',password:'p');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(()=>FlutterSecureStorage.setMockInitialValues({}));

  test('explicit local workspace never resolves credentials for a remote profile', () async {
    final credentials=CredentialStore();
    await credentials.saveProfile(remote);
    await credentials.setActiveProfile(localWorkspaceId);
    expect(await credentials.readWebDav(),isNull);
    expect((await credentials.readProfiles()).single.id,remote.id);
    expect(await credentials.readActiveProfileId(),localWorkspaceId);
  });

  test('legacy migration preserves an explicitly selected local workspace', () async {
    FlutterSecureStorage.setMockInitialValues({
      'webdav.url':'https://example.test/vault/',
      'webdav.username':'u','webdav.password':'p',
      'webdav.activeProfile.v2':localWorkspaceId,
    });
    final credentials=CredentialStore();
    expect(await credentials.readProfiles(),hasLength(1));
    expect(await credentials.readActiveProfileId(),localWorkspaceId);
    expect(await credentials.readWebDav(),isNull);
  });

  test('local workspace works without network, persists its PIN and keeps remote and local notes separate', () async {
    final root=await Directory.systemTemp.createTemp('vellum-local-workspace-');
    addTearDown(()=>root.delete(recursive:true));
    final credentials=CredentialStore();
    final vault=TestVault(root);
    final sync=TestSync(vault);
    final first=controller(credentials,vault,sync);
    await first.initialize();
    await first.startLocalWorkspace(pin:'1234');
    expect(first.localWorkspaceActive,isTrue);
    expect(first.webDav,isNull);
    expect(await credentials.readActiveProfileId(),localWorkspaceId);
    expect(await credentials.verifyPin('1234'),isTrue);
    await vault.saveLocal('Local.md','# Local');

    await credentials.saveProfile(remote);
    final restartedVault=TestVault(root);
    final restartedSync=TestSync(restartedVault);
    final restarted=controller(credentials,restartedVault,restartedSync);
    await restarted.initialize();
    expect(restarted.localWorkspaceActive,isTrue);
    expect(restarted.locked,isTrue);
    expect(restarted.webDav,isNull);
    expect(restartedSync.remoteSyncs,0);
    expect(await restarted.unlock(pin:'1234'),isTrue);
    expect((await restartedVault.read('Local.md'))?.text,'# Local');

    await restarted.switchWebDavProfile(remote.id,syncCurrent:false);
    expect(restarted.localWorkspaceActive,isFalse);
    expect(await restartedVault.read('Local.md'),isNull);
    await restartedVault.saveLocal('Remote.md','# Remote');
    await restarted.startLocalWorkspace(pin:'9999',syncCurrent:false);
    expect(restarted.localWorkspaceActive,isTrue);
    expect((await restartedVault.read('Local.md'))?.text,'# Local');
    expect(await restartedVault.read('Remote.md'),isNull);
    expect(await credentials.verifyPin('1234'),isTrue);
    expect(await credentials.verifyPin('9999'),isFalse);
    expect(restartedSync.activeProfile,isNull);
  });

  test('local workspace cannot be opened while the application is locked', () async {
    final root=await Directory.systemTemp.createTemp('vellum-local-lock-');
    addTearDown(()=>root.delete(recursive:true));
    final credentials=CredentialStore();
    final vault=TestVault(root);
    final session=controller(credentials,vault,TestSync(vault))..locked=true;
    await expectLater(session.startLocalWorkspace(pin:'1234'),throwsA(isA<StateError>()));
    expect(await credentials.hasPin,isFalse);
  });

  test('clear-cache operation cannot erase standalone local notes', () async {
    final root=await Directory.systemTemp.createTemp('vellum-local-clear-');
    addTearDown(()=>root.delete(recursive:true));
    final vault=TestVault(root);
    await vault.initializeLocal(imageCacheLimitBytes:1024);
    await vault.saveLocal('Note.md','# Keep me');
    final settings=SettingsController(CredentialStore(),vault);
    settings.configureProfiles([],localWorkspaceId);
    await expectLater(settings.clearCurrentVaultCache(),throwsA(isA<StateError>()));
    expect((await vault.read('Note.md'))?.text,'# Keep me');
  });

  test('saving in a deliberately local workspace is not shown as a network error', () async {
    final root=await Directory.systemTemp.createTemp('vellum-local-save-');
    addTearDown(()=>root.delete(recursive:true));
    final vault=TestVault(root);
    await vault.initializeLocal(imageCacheLimitBytes:1024);
    final sync=SyncController(vault);
    addTearDown(sync.dispose);
    sync.configure(null);
    await sync.saveNote('Test.md','# Local save');
    expect((await vault.read('Test.md'))?.text,'# Local save');
    expect(sync.operationNoticeIsError,isFalse);
  });
}
