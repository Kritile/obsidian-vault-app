import 'dart:convert';
import 'dart:typed_data';
import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pavel_vault/src/core/vault/portable_notes_backup.dart';
import 'package:pavel_vault/src/core/vault/vault_models.dart';

VaultDocument note(String path, String content, {bool remote = false, bool metadata = false}) =>
    VaultDocument(path: path, bytes: Uint8List.fromList(utf8.encode(content)),
      modifiedAt: DateTime.utc(2026, 12, 24), remoteOnly: remote, metadataOnly: metadata);

void main() {
  test('ZIP contains exact local Markdown and Bases; excludes protected and unavailable entries', () {
    final docs = [
      note('Areas/Растения/Лист.md', '---\ntype: plant\n---\n# Лист'),
      note('Areas/Plants.base', 'filters: []'),
      note('__ordinary.md', 'ordinary note'),
      note('Areas/Creditinals/password.md', 'should never be included'),
      note('.obsidian/settings.md', 'plugin setting'),
      note('Areas/remote.md', '', remote: true),
      note('Areas/unloaded.md', '', metadata: true),
      note('Attachments/example.png', 'attachment'),
    ];
    final created = DateTime.utc(2026, 12, 24, 4);
    final backup = buildPortableNotesBackup(PortableNotesBackupInput(documents: docs, createdAt: created));
    expect(backup.included, 3);
    expect(backup.excluded, 5);
    final archive = ZipDecoder().decodeBytes(backup.bytes);
    final files = {for (final entry in archive.files) entry.name: utf8.decode(entry.content)};
    expect(files.keys.toSet(), {'Vellum-backup.json','vault/Areas/Растения/Лист.md','vault/Areas/Plants.base','vault/__ordinary.md'});
    expect(files['vault/Areas/Растения/Лист.md'], docs[0].text);
    expect(files['vault/Areas/Plants.base'], docs[1].text);
    final manifest = jsonDecode(files['Vellum-backup.json']!) as Map;
    expect(manifest['format'], 'vellum-notes-backup-v1');
    expect(manifest['createdAt'], created.toIso8601String());
    expect(manifest['included'], 3);
    expect(manifest['excluded'], 5);
    expect(files.values.join(), isNot(contains('should never be included')));
  });

  test('unsafe or ambiguous export paths are rejected rather than overwritten', () {
    final now = DateTime.utc(2026, 12, 24);
    for (final paths in [
      ['../escape.md'],
      ['Area/../escape.md'],
      [r'Area\escape.md'],
      ['C:/escape.md'],
      ['Area/Name.md','area/name.md'],
    ]) {
      expect(() => buildPortableNotesBackup(PortableNotesBackupInput(
          documents: paths.map((path) => note(path, 'x')).toList(),
          createdAt: now)), throwsA(isA<FormatException>()));
    }
  });

  test('backup enforces bounded memory and refuses an empty export', () {
    final now = DateTime.utc(2026, 12, 24);
    expect(() => buildPortableNotesBackup(PortableNotesBackupInput(
        documents: [note('a.md', '12345')], createdAt: now, maxBytes: 4)),
      throwsA(isA<StateError>()));
    expect(() => buildPortableNotesBackup(PortableNotesBackupInput(
        documents: [note('photo.jpg', 'image')], createdAt: now)),
      throwsA(isA<StateError>()));
  });
}
