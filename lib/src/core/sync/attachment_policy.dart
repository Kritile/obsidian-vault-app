import 'dart:convert';
import 'dart:typed_data';

/// Per-vault offline policy. Changing the policy never evicts existing files.
enum AttachmentOfflineMode { full, onDemand, hybrid }

class AttachmentPolicy {
  const AttachmentPolicy({
    this.mode = AttachmentOfflineMode.full,
    this.offlineFolders = const {},
    this.pinnedPaths = const {},
  });

  // Not a vault file; encrypted alongside this profile's sync state.
  static const storeKey = '__attachment_offline_policy_v1__';

  final AttachmentOfflineMode mode;
  final Set<String> offlineFolders;
  final Set<String> pinnedPaths;

  /// Keep everything that may be read by note, Base and application indexes.
  /// Only recognizable binary attachments qualify for delayed downloading.
  static const _attachmentExtensions = <String>{
    'png',
    'jpg',
    'jpeg',
    'webp',
    'gif',
    'svg',
    'bmp',
    'heic',
    'tif',
    'tiff',
    'ico',
    'avif',
    'pdf',
    'mp3',
    'm4a',
    'aac',
    'flac',
    'wav',
    'opus',
    'ogg',
    'mp4',
    'mkv',
    'mov',
    'avi',
    'webm',
    'm4v',
    'zip',
    '7z',
    'rar',
    'tar',
    'gz',
    'epub',
    'mobi',
    'azw',
    'azw3',
    'fb2',
    'cbz',
    'cbr',
    'doc',
    'docx',
    'xls',
    'xlsx',
    'ppt',
    'pptx',
    'stl',
    'step',
    'stp',
    '3mf',
    'obj',
    'blend',
    'bin',
    'ttf',
    'otf',
    'woff',
    'woff2',
  };

  static bool safePath(String path) =>
      path.isNotEmpty &&
      !path.startsWith('/') &&
      !path.contains('\\') &&
      !path.contains('\u0000') &&
      path
          .split('/')
          .every((part) => part.isNotEmpty && part != '.' && part != '..');

  static bool isAttachment(String path) {
    if (!safePath(path) ||
        path.split('/').any((part) => part.startsWith('.'))) {
      return false;
    }
    final filename = path.split('/').last;
    final dot = filename.lastIndexOf('.');
    if (dot <= 0) return false;
    return _attachmentExtensions.contains(
      filename.substring(dot + 1).toLowerCase(),
    );
  }

  bool shouldDownload(String path) =>
      !isAttachment(path) ||
      mode == AttachmentOfflineMode.full ||
      pinnedPaths.contains(path) ||
      (mode == AttachmentOfflineMode.hybrid &&
          offlineFolders.any((folder) => path.startsWith('$folder/')));

  AttachmentPolicy copyWith({
    AttachmentOfflineMode? mode,
    Set<String>? offlineFolders,
    Set<String>? pinnedPaths,
  }) => AttachmentPolicy(
    mode: mode ?? this.mode,
    offlineFolders: offlineFolders ?? this.offlineFolders,
    pinnedPaths: pinnedPaths ?? this.pinnedPaths,
  );

  AttachmentPolicy pin(String path, bool value) {
    if (!isAttachment(path)) throw ArgumentError.value(path, 'path');
    final paths = {...pinnedPaths};
    if (value) {
      paths.add(path);
    } else {
      paths.remove(path);
    }
    return copyWith(pinnedPaths: Set.unmodifiable(paths));
  }

  AttachmentPolicy pinMany(Iterable<String> selection,bool value){
    final requested=selection.toSet();
    if(!requested.every(isAttachment))throw ArgumentError('Некорректный выбор вложений');
    final paths={...pinnedPaths};
    if(value){paths.addAll(requested);}else{paths.removeAll(requested);}
    return copyWith(pinnedPaths:Set.unmodifiable(paths));
  }

  Uint8List encode() => Uint8List.fromList(
    utf8.encode(
      jsonEncode({
        'version': 1,
        'mode': mode.name,
        'offlineFolders': offlineFolders.toList()..sort(),
        'pinnedPaths': pinnedPaths.toList()..sort(),
      }),
    ),
  );

  static AttachmentPolicy decode(Uint8List bytes) {
    final json = jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;
    if (json['version'] != 1) {
      throw const FormatException('Unknown attachment policy version');
    }
    final mode = AttachmentOfflineMode.values.byName(json['mode'] as String);
    final folders = Set<String>.from(json['offlineFolders'] as List);
    final pins = Set<String>.from(json['pinnedPaths'] as List);
    if (!folders.every(safePath) || !pins.every(isAttachment)) {
      throw const FormatException('Invalid attachment selection');
    }
    return AttachmentPolicy(
      mode: mode,
      offlineFolders: Set.unmodifiable(folders),
      pinnedPaths: Set.unmodifiable(pins),
    );
  }
}
