import 'package:flutter_test/flutter_test.dart';
import 'package:pavel_vault/src/core/markdown/obsidian_parser.dart';
import 'package:pavel_vault/src/core/markdown/work_entry_codec.dart';
import 'package:pavel_vault/src/core/vault/vault_index.dart';
import 'package:pavel_vault/src/core/vault/vault_models.dart';
import 'package:pavel_vault/src/core/vault/workspace_navigation.dart';
import 'package:pavel_vault/src/core/vault/vault_repository.dart';

final parser = ObsidianParser();

VaultDocument doc(String path, String text, {bool remote = false}) =>
    VaultDocument(path: path, bytes: parser.encode(text),
      modifiedAt: DateTime.utc(2026, 12, 24),
      metadataOnly: remote, remoteOnly: remote);

VaultIndex fixture() => VaultIndex(parser, WorkEntryCodec())..rebuild([
  doc('Areas/Botany/Роза.md', '---\naliases: [Rose]\ntags: [plants]\n---\n# Роза\nЦветение'),
  doc('Notes/Роза.md', '# Роза\nДругой экземпляр'),
  doc('Areas/Botany/Log.md', '# Уход\n[[Rose]] [[Areas/Botany/Роза]] [[Роза]] ![[Media/leaf.png]] [[Неизвестно]]'),
  doc('Notes/Another.md', '# Другое\nРоза и цветение'),
  doc('Archive/Old.md', '# Роза\nархив'),
  doc('Areas/Creditinals/secret.md', '# Роза\nprivate'),
  doc('Media/leaf.png', '', remote: true),
]);

void main() {
  test('palette searches full long note text while still ignoring fenced code',(){
    final content='# Long\n${List.filled(81000,'a').join()}\nИскомый фрагмент ёжик\n```js\nprivateCodeNeedle\n```\n';
    final index=VaultIndex(parser,WorkEntryCodec())..rebuild([
      doc('Notes/Long.md',content),
      doc('Notes/Other.md','# Other\n unrelated'),
    ]);
    final nav=WorkspaceNavigation(index.notes,index.documents);
    expect(nav.search('ежик фрагмент').single.note.document.path,'Notes/Long.md');
    expect(nav.search('ежик').single.context,contains('ежик'));
    expect(nav.search('privateCodeNeedle'),isEmpty);
    expect(nav.search('ежик').single.note.document.path,'Notes/Long.md');
  });

  test('explicit note paths are not ambiguous when a duplicate title exists', () {
    final index = fixture();
    expect(index.resolveLink('Areas/Botany/Роза', fromPath: 'Notes/Another.md')?.document.path,
        'Areas/Botany/Роза.md');
    expect(index.resolveLink('Роза', fromPath: 'Notes/Another.md')?.document.path,
        'Notes/Роза.md');
    expect(index.resolveLink('Роза', fromPath: 'Daily/Today.md'), isNull);
  });
  test('palette prioritizes title and alias, searches tags and excludes private/archive', () {
    final index = fixture();
    final nav = WorkspaceNavigation(index.notes, index.documents);
    expect(nav.search('rose').first.note.document.path, 'Areas/Botany/Роза.md');
    final hits = nav.search('роза');
    expect(hits.first.note.title, 'Роза');
    expect(hits.map((e) => e.note.document.path), isNot(contains('Archive/Old.md')));
    expect(hits.map((e) => e.note.document.path), isNot(contains('Areas/Creditinals/secret.md')));
    expect(nav.search('#plants цветение').single.note.document.path, 'Areas/Botany/Роза.md');
  });
  test('diagnostics do not report deferred attachments as missing', () {
    final index = fixture();
    final nav = WorkspaceNavigation(index.notes, index.documents);
    final health = nav.diagnostics();
    expect(health.remoteAttachments, 1);
    expect(health.issues.where((e) => e.kind == WorkspaceIssueKind.missingLink)
        .map((e) => e.target), contains('Неизвестно'));
    expect(health.issues.map((e) => e.target), isNot(contains('Media/leaf.png')));
    expect(health.issues.where((e) => e.kind == WorkspaceIssueKind.duplicateName), isNotEmpty);
  });
  test('profile-local command state is reserved, similarly named note is not', () {
    expect(isInternalVaultStoreKey(workspacePinsKey), isTrue);
    expect(isInternalVaultStoreKey('__vellum_workspace_recent_v1__'),isTrue);
    expect(isLocalVaultPreferenceKey('__vellum_workspace_recent_v1__'),isTrue);
    expect(isInternalVaultStoreKey('__vellum_workspace_recent_v1__.md'),isFalse);
    expect(isInternalVaultStoreKey('$workspacePinsKey.md'), isFalse);
    final pins = WorkspacePins.decode(WorkspacePins(['a.md', 'a.md', 'b.md']).encode());
    expect(pins.paths, ['a.md', 'b.md']);
    expect(pins.toggle('a.md').paths, ['b.md']);
  });
}
