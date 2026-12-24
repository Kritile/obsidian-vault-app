import '../../app/sync_controller.dart';
import '../../app/vault_controller.dart';
import '../crypto/encrypted_object_store.dart';
import 'life_hub.dart';

class MusicBatchResult {
  const MusicBatchResult({required this.completed,required this.remaining,this.error});
  final List<String> completed,remaining;
  final String? error;
}

class MusicStatusService {
  MusicStatusService(this.vault,this.sync);
  final VaultController vault;
  final SyncController sync;
  Future<MusicBatchResult> record({
    required List<MusicTrack> selected,required bool downloaded,
    required EncryptedObjectStore expectedStore,
    void Function(int completed,int total)? onProgress,
  })async=>const MusicBatchResult(completed:[],remaining:[]);
}
