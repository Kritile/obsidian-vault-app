import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../app/providers.dart';
import '../core/cache/image_cache_service.dart';
import '../core/crypto/encrypted_object_store.dart';
import 'app_motion.dart';

class CachedVaultImage extends ConsumerStatefulWidget {
  const CachedVaultImage({
    required this.source,
    this.notePath,
    this.fit = BoxFit.cover,
    this.placeholder,
    super.key,
  });

  final String source;
  final String? notePath;
  final BoxFit fit;
  final Widget? placeholder;

  @override
  ConsumerState<CachedVaultImage> createState() => _CachedVaultImageState();
}

class _CachedVaultImageState extends ConsumerState<CachedVaultImage> {
  ImageCacheService? _cache;
  String? _source, _notePath, _lastDeferred;
  Future<VaultImageResult>? _future;
  bool _loadingAttachment = false;

  Future<VaultImageResult> _load(
    ImageCacheService cache,
    String source,
    String? notePath,
  ) async {
    final result = await cache.loadWithDeferred(source, notePath: notePath);
    if (identical(_cache, cache) &&
        _source == source &&
        _notePath == notePath) {
      _lastDeferred = result.deferredPath;
    }
    return result;
  }

  @override
  Widget build(BuildContext context) {
    final vault = ref.watch(vaultControllerProvider);
    final cache = vault.imageCache;
    final store=vault.ready?vault.store:null;
    final deferred = _lastDeferred;
    // Keep a single Future per image/source/profile. If another screen
    // downloads a deferred image, the updated index can expose it here.
    final hydrated =
        deferred != null &&
        vault.documents.any(
          (file) => file.path == deferred && !file.remoteOnly,
        );
    if (!identical(_cache, cache) ||
        _source != widget.source ||
        _notePath != widget.notePath ||
        _future == null ||
        hydrated) {
      _cache = cache;
      _source = widget.source;
      _notePath = widget.notePath;
      _lastDeferred = null;
      _future = _load(cache, widget.source, widget.notePath);
    }
    final sync = ref.watch(syncControllerProvider);
    final motion = ref.watch(settingsControllerProvider).motionPreference;
    return FutureBuilder(
      key: ObjectKey(_future),
      future: _future,
      builder: (context, snapshot) {
        final bytes = snapshot.data?.bytes;
        final cloudPath = snapshot.data?.deferredPath;
        return AnimatedSwitcher(
          duration: motionDuration(context, motion),
          switchInCurve: motionCurve(motion),
          child: bytes != null
              ? Image.memory(
                  bytes,
                  key: ValueKey(widget.source),
                  fit: widget.fit,
                  gaplessPlayback: true,
                  errorBuilder: (_, _, _) =>
                      widget.placeholder ??
                      const Icon(Icons.broken_image_outlined),
                )
              : Container(
                  key: ValueKey(cloudPath ?? 'placeholder'),
                  color: Theme.of(context).colorScheme.surfaceContainerHighest,
                  child: cloudPath == null
                      ? widget.placeholder ??
                            const Center(child: Icon(Icons.image_outlined))
                      : Center(
                          child: IconButton(
                            tooltip: 'Загрузить изображение из WebDAV',
                            onPressed:
                                sync.activeProfile == null || store==null ||
                                    sync.busy ||
                                    _loadingAttachment
                                ? null
                                : () => _download(cloudPath,store),
                            icon: _loadingAttachment
                                ? const SizedBox.square(
                                    dimension: 18,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  )
                                : const Icon(Icons.cloud_download_outlined),
                          ),
                        ),
                ),
        );
      },
    );
  }

  Future<void> _download(String path,EncryptedObjectStore expectedStore) async {
    setState(() => _loadingAttachment = true);
    try {
      await ref.read(syncControllerProvider).downloadAttachment(path,expectedStore:expectedStore);
      if (!mounted) return;
      final vault=ref.read(vaultControllerProvider);
      if(!vault.ready||!identical(vault.store,expectedStore))return;
      setState(() => _future = null);
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Изображение недоступно: $error')));
    } finally {
      if (mounted) setState(() => _loadingAttachment = false);
    }
  }
}
