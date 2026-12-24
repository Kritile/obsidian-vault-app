import 'package:flutter_test/flutter_test.dart';
import 'package:pavel_vault/src/core/sync/attachment_download_plan.dart';
import 'package:pavel_vault/src/core/sync/attachment_policy.dart';
import 'package:pavel_vault/src/core/vault/vault_models.dart';

VaultFileMetadata item(String path, int? size, {bool cloud = true}) =>
  VaultFileMetadata(path:path, contentHash:null,size:size,remoteOnly:cloud);

void main() {
  test('hybrid plan counts only selected cloud-only binary attachments, no duplicate paths', () {
    final catalogue = [
      item('Books/a.pdf',100), item('Books/More/b.epub',200),
      item('Bookshelf/c.pdf',500), item('Images/photo.png',null),
      item('Books/offline.pdf',100,cloud:false), item('Books/a.pdf',100),
      item('Books/Note.md',100), item('.obsidian/icon.png',100),
      item('Other/pinned.mp3',400),
    ];
    final plan = AttachmentDownloadPlan.fromCatalogue(catalogue,
      const AttachmentPolicy(mode:AttachmentOfflineMode.hybrid,
        offlineFolders:{'Books'}, pinnedPaths:{'Other/pinned.mp3'}));
    expect(plan.alreadyLocal,1);
    expect(plan.selectedCloud,3);
    expect(plan.remainingCloud,2);
    expect(plan.knownBytes,700);
    expect(plan.unknownSizes,0);
  });

  test('full plan distinguishes unknown sizes from known zero and on-demand preserves local files', () {
    final catalogue = [item('a.pdf',null),item('b.jpg',0),item('c.flac',700),item('d.pdf',500,cloud:false)];
    final full = AttachmentDownloadPlan.fromCatalogue(catalogue,const AttachmentPolicy());
    expect(full.selectedCloud,3);
    expect(full.knownBytes,700);
    expect(full.unknownSizes,1);
    expect(full.remainingCloud,0);
    final deferred = AttachmentDownloadPlan.fromCatalogue(catalogue,
      const AttachmentPolicy(mode:AttachmentOfflineMode.onDemand));
    expect(deferred.selectedCloud,0);
    expect(deferred.remainingCloud,3);
    expect(deferred.alreadyLocal,1);
    expect(deferred.unknownSizes,0);
  });
}
