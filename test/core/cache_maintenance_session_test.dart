import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:pavel_vault/src/app/report_controller.dart';
import 'package:pavel_vault/src/app/session_controller.dart';
import 'package:pavel_vault/src/app/settings_controller.dart';
import 'package:pavel_vault/src/app/sync_controller.dart';
import 'package:pavel_vault/src/app/vault_controller.dart';
import 'package:pavel_vault/src/core/crypto/credential_store.dart';
import 'package:pavel_vault/src/core/crypto/encrypted_object_store.dart';
import 'package:pavel_vault/src/core/sync/webdav_profile.dart';

class _Sync extends SyncController{
  _Sync(super.vault);
  bool failClose=false;
  bool stopped=false;
  @override
  bool get lastFullSyncCancelled=>stopped;
  int configurations=0;
  @override
  Future<void> synchronize()async{}
  @override
  Future<void> close()async{
    if(failClose)throw StateError('close failed');
  }
  @override
  void configure(WebDavProfile? profile){activeProfile=profile;configurations++;}
}
class _Settings extends SettingsController{
  _Settings(super.credentials,super.vault);
  int clears=0;
  final started=Completer<void>(),gate=Completer<void>();
  @override
  Future<void> clearCurrentVaultCache()async{clears++;}
  @override
  Future<void> clearInactiveVaultCaches()async{clears++;started.complete();await gate.future;}
}
({VaultController vault,_Sync sync,_Settings settings,SessionController session}) fixture(){
  final vault=VaultController()..ready=true..store=EncryptedObjectStore();
  final credentials=CredentialStore();
  final sync=_Sync(vault);
  final settings=_Settings(credentials,vault);
  final profile=WebDavProfile(id:'profile-test',name:'Test',baseUrl:Uri.parse('https://example.invalid'),username:'test',password:'test');
  final session=SessionController(credentials:credentials,vault:vault,sync:sync,settings:settings,reports:ReportController(vault))
    ..activeProfileId=profile.id..webDavProfiles=[profile];
  sync.activeProfile=profile;
  return(vault:vault,sync:sync,settings:settings,session:session);
}
void main(){

  test('stopped preliminary sync cancels cache cleanup before removing anything',()async{
    final f=fixture();f.sync.stopped=true;
    await expectLater(f.session.clearCurrentOfflineCache(expectedProfileId:'profile-test',expectedStore:f.vault.store),throwsStateError);
    expect(f.settings.clears,0);
    expect(f.sync.activeProfile?.id,'profile-test');
  });

  test('failed sync engine close restores the original profile before ending cleanup',()async{
    final f=fixture();f.sync.failClose=true;
    await expectLater(f.session.clearCurrentOfflineCache(expectedProfileId:'profile-test',expectedStore:f.vault.store),throwsStateError);
    expect(f.settings.clears,0);
    expect(f.sync.configurations,1);
    expect(f.sync.activeProfile?.id,'profile-test');
    expect(f.session.busy,isFalse);
  });
  test('inactive cache maintenance holds session busy until cleanup completes',()async{
    final f=fixture();
    final work=f.session.clearInactiveOfflineCaches(expectedProfileId:'profile-test',expectedStore:f.vault.store);
    await f.settings.started.future;
    final wasBusy=f.session.busy;
    f.settings.gate.complete();await work;
    expect(wasBusy,isTrue);
    expect(f.session.busy,isFalse);
  });
  test('inactive cache cleanup refuses locked or switched workspace before touching data',()async{
    final f=fixture();f.session.locked=true;
    // Allow old unguarded stub to finish, not hang test.
    f.settings.gate.complete();
    await expectLater(f.session.clearInactiveOfflineCaches(expectedProfileId:'profile-test',expectedStore:f.vault.store),throwsStateError);
    expect(f.settings.clears,0);
  });
}
