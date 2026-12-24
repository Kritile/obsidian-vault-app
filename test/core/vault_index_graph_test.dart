import 'package:flutter_test/flutter_test.dart';
import 'package:pavel_vault/src/core/markdown/obsidian_parser.dart';
import 'package:pavel_vault/src/core/markdown/work_entry_codec.dart';
import 'package:pavel_vault/src/core/vault/vault_index.dart';
import 'package:pavel_vault/src/core/vault/vault_models.dart';

void main() {
  test('browser search includes note paths, aliases and Russian е/ё without stale revisions',(){
    final parser=ObsidianParser();
    final index=VaultIndex(parser,WorkEntryCodec())..rebuild([
      _document(parser,'Areas/Растения/Фикус.md','---\naliases: [Ёлочка]\n---\n# Растение\nСтарый текст'),
      _document(parser,'Attachments/Ёлка.png','fixture'),
    ]);
    expect(index.search('растения/фикус').single.title,'Растение');
    expect(index.search('елочка').single.title,'Растение');
    expect(index.searchFiles('елка').single.path,'Attachments/Ёлка.png');
    expect(index.search('старый текст'),hasLength(1));
    index.rebuild([_document(parser,'Areas/Растения/Фикус.md','# Растение\nНовый текст')]);
    expect(index.search('старый текст'),isEmpty);
    expect(index.search('елочка'),isEmpty);
    expect(index.search('новый текст'),hasLength(1));
  });

  test('rebuilding from own document list does not erase the index',(){
    final parser=ObsidianParser();
    final index=VaultIndex(parser,WorkEntryCodec())..rebuild([
      _document(parser,'Note.md','# Note'),_document(parser,'Other.md','# Other\n[[Note]]'),
    ]);
    final prior=index.byPath('Note.md');
    index.rebuild(index.documents);
    expect(index.documents,hasLength(2));
    expect(index.byPath('Note.md'),same(prior));
    expect(index.backlinks(prior!).single.document.path,'Other.md');
  });

  test('backlinks invalidate when a formerly unique reference becomes ambiguous',(){
    final parser=ObsidianParser();
    final index=VaultIndex(parser,WorkEntryCodec())..rebuild([
      _document(parser,'A/Note.md','# Note'),_document(parser,'Daily/Today.md','# Today\n[[Note]]'),
    ]);
    final note=index.byPath('A/Note.md')!;
    expect(index.backlinks(note),hasLength(1));
    index.rebuild([...index.documents,_document(parser,'B/Note.md','# Duplicate')]);
    expect(index.backlinks(note),isEmpty);
  });

  test('explicit and same-folder paths beat ambiguous basenames', () {
    final parser = ObsidianParser();
    final index = VaultIndex(parser, WorkEntryCodec())..rebuild([
      _document(parser, 'Areas/Alpha.md', '# Alpha'),
      _document(parser, 'Notes/Alpha.md', '# Alpha'),
    ]);
    expect(index.resolveLink('Areas/Alpha', fromPath: 'Notes/Today.md')?.document.path,
        'Areas/Alpha.md');
    expect(index.resolveLink('Alpha', fromPath: 'Notes/Today.md')?.document.path,
        'Notes/Alpha.md');
    expect(index.resolveLink('Alpha', fromPath: 'Daily/Today.md'), isNull);
  });

  test('resolves aliases and builds backlinks and related notes', () {
    final parser = ObsidianParser();
    final index = VaultIndex(parser, WorkEntryCodec());
    index.rebuild([
      _document(
        parser,
        'Projects/Alpha.md',
        '---\naliases: [A]\ntags: [work]\n---\n# Alpha',
      ),
      _document(
        parser,
        'Daily/Today.md',
        '---\ntags: [daily]\n---\n# Today\n[[A]]',
      ),
      _document(
        parser,
        'Notes/Related.md',
        '---\ntags: [work]\n---\n# Related',
      ),
    ]);

    final alpha = index.byPath('Projects/Alpha.md')!;
    expect(
      index.resolveLink('A', fromPath: 'Daily/Today.md')?.document.path,
      'Projects/Alpha.md',
    );
    expect(index.backlinks(alpha).map((item) => item.title), contains('Today'));
    expect(
      index.related(alpha).map((item) => item.title),
      containsAll(['Today', 'Related']),
    );
  });
}

VaultDocument _document(ObsidianParser parser, String path, String source) =>
    VaultDocument(
      path: path,
      bytes: parser.encode(source),
      modifiedAt: DateTime(2026),
    );
