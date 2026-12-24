import '../../app/sync_controller.dart';
import '../../app/vault_controller.dart';
import '../crypto/encrypted_object_store.dart';
import 'vault_models.dart';

class PlantIdentityService {
  PlantIdentityService(this.vault,this.sync,{String Function()? generateId});
  final VaultController vault;
  final SyncController sync;
  Future<String> assign(ParsedNote note,{required EncryptedObjectStore expectedStore})async=>'';
}
