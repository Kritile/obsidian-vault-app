import 'dart:typed_data';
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
  throw UnimplementedError('Portable notes backup');
}
