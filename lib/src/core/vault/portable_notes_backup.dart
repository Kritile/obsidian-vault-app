import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';

import 'vault_repository.dart';
import 'vault_models.dart';

class PortableNotesBackupInput {
  const PortableNotesBackupInput({required this.documents, required this.createdAt, this.maxBytes = 64 * 1024 * 1024});
  final List<VaultDocument> documents;
  final DateTime createdAt;
  final int maxBytes;
}

class PortableNotesBackup {
  const PortableNotesBackup({required this.bytes, required this.included, required this.excluded});
  final Uint8List bytes;
  final int included;
  final int excluded;
}

PortableNotesBackup buildPortableNotesBackup(PortableNotesBackupInput input) {
  final selected = <VaultDocument>[];
  final paths = <String, String>{};
  var totalBytes = 0;
  var excluded = 0;
  for (final document in input.documents) {
    final path = document.path;
    if ((!document.isMarkdown && !document.isBase) ||
        document.remoteOnly ||
        document.metadataOnly ||
        isInternalVaultStoreKey(path)) {
      excluded++;
      continue;
    }
    final parts = path.split('/');
    _validateExportPath(parts);
    if (parts.any(_protectedSegment)) {
      excluded++;
      continue;
    }
    final lower = path.toLowerCase();
    if (paths.containsKey(lower)) {
      throw const FormatException('Неоднозначные имена файлов для ZIP');
    }
    paths[lower] = path;
    totalBytes += document.bytes.length;
    if (totalBytes > input.maxBytes || selected.length >= 10000) {
      throw StateError('Слишком большой объём заметок для одного ZIP');
    }
    selected.add(document);
  }
  if (selected.isEmpty) throw StateError('Нет локальных заметок для экспорта');

  // Do not create archives with collisions between a file and a folder or
  // with differently cased directory aliases on case-insensitive systems.
  final directories = <String, String>{};
  for (final path in paths.values) {
    final parts = path.split('/');
    for (var i = 1; i < parts.length; i++) {
      final folder = parts.take(i).join('/');
      final lower = folder.toLowerCase();
      if (paths.containsKey(lower) ||
          directories.containsKey(lower) && directories[lower] != folder) {
        throw const FormatException('Неоднозначные пути папок для ZIP');
      }
      directories[lower] = folder;
    }
  }
  selected.sort((a, b) => a.path.compareTo(b.path));
  final archive = Archive();
  final manifest = utf8.encode(jsonEncode({
    'format': 'vellum-notes-backup-v1',
    'createdAt': input.createdAt.toUtc().toIso8601String(),
    'included': selected.length,
    'excluded': excluded,
    'scope': 'local Markdown and Obsidian Bases only; not a full vault export',
    'encrypted': false,
  }));
  archive.addFile(ArchiveFile('Vellum-backup.json', manifest.length, manifest));
  for (final document in selected) {
    archive.addFile(ArchiveFile(
      'vault/${document.path}',
      document.bytes.length,
      document.bytes,
    ));
  }
  return PortableNotesBackup(
    bytes: ZipEncoder().encodeBytes(archive),
    included: selected.length,
    excluded: excluded,
  );
}

void _validateExportPath(List<String> parts) {
  final invalid = RegExp(r'[<>:"|?*]');
  final reserved = RegExp(r'^(CON|PRN|AUX|NUL|COM[1-9]|LPT[1-9])(?:\.|$)', caseSensitive: false);
  for (final part in parts) {
    if (part.isEmpty || part == '.' || part == '..' ||
        part.codeUnits.contains(92) || invalid.hasMatch(part) ||
        part.endsWith('.') || part.endsWith(' ') ||
        part.codeUnits.any((unit) => unit < 32 || unit == 127) ||
        reserved.hasMatch(part)) {
      throw const FormatException('Недопустимый или непереносимый путь в ZIP');
    }
  }
}

bool _protectedSegment(String segment) {
  final lower = segment.toLowerCase();
  const sensitive = {'creditinals', 'credentials', 'passwords', 'пароли', 'секреты'};
  return segment.startsWith('.') || sensitive.contains(lower);
}
