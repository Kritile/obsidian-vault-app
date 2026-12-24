import '../../app/sync_controller.dart';
import '../../app/vault_controller.dart';
import '../crypto/encrypted_object_store.dart';

typedef CareTarget = ({String path,String id});

class CareBatchService {
  CareBatchService(this.vault,this.sync);
  final VaultController vault;
  final SyncController sync;

  Future<int> record({
    required List<CareTarget> targets, required String action, required DateTime at,
    required EncryptedObjectStore expectedStore, String result='', String comment='',
  }) async => 0;
}
