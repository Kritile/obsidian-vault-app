import '../../app/sync_controller.dart';
import '../../app/vault_controller.dart';
import '../crypto/encrypted_object_store.dart';
import 'vault_models.dart';

class PlantBatchResult {
  const PlantBatchResult({required this.completed,required this.remaining,this.error});
  final List<String> completed,remaining;
  final String? error;
}

class PlantCareBatchService {
  PlantCareBatchService(this.vault,this.sync);
  final VaultController vault;
  final SyncController sync;
  Future<PlantBatchResult> record({
    required List<ParsedNote> plants,required String action,required DateTime at,
    required EncryptedObjectStore expectedStore,String comment='',
    void Function(int completed,int total)? onProgress,
  })async=>const PlantBatchResult(completed:[],remaining:[]);
}
