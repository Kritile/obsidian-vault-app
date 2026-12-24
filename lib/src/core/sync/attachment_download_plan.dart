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
  ) => const AttachmentDownloadPlan(alreadyLocal:0, selectedCloud:0,
    remainingCloud:0, knownBytes:0, unknownSizes:0);
}
