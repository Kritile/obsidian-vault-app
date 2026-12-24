import '../vault/vault_models.dart';
import 'attachment_policy.dart';

class AttachmentDownloadPlan {
  const AttachmentDownloadPlan({
    required this.alreadyLocal,
    required this.selectedCloud,
    required this.remainingCloud,
    required this.knownBytes,
    required this.unknownSizes,
  });
  final int alreadyLocal;
  final int selectedCloud;
  final int remainingCloud;
  final int knownBytes;
  final int unknownSizes;

  static AttachmentDownloadPlan fromCatalogue(
    Iterable<VaultFileMetadata> catalogue, AttachmentPolicy policy,
  ) {
    final seen = <String>{};
    var alreadyLocal = 0, selectedCloud = 0, remainingCloud = 0,
        knownBytes = 0, unknownSizes = 0;
    for (final item in catalogue) {
      if (!AttachmentPolicy.isAttachment(item.path) || !seen.add(item.path)) continue;
      if (!item.remoteOnly) {
        alreadyLocal++;
      } else if (policy.shouldDownload(item.path)) {
        selectedCloud++;
        final size = item.size;
        if (size == null || size < 0) {
          unknownSizes++;
        } else {
          knownBytes += size;
        }
      } else {
        remainingCloud++;
      }
    }
    return AttachmentDownloadPlan(alreadyLocal: alreadyLocal,
      selectedCloud: selectedCloud, remainingCloud: remainingCloud,
      knownBytes: knownBytes, unknownSizes: unknownSizes);
  }
}
