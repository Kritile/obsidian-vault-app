import 'package:flutter_test/flutter_test.dart';
import 'dart:convert';
import 'dart:typed_data';
import 'package:pavel_vault/src/core/markdown/obsidian_parser.dart';
import 'package:pavel_vault/src/core/vault/vault_models.dart';
import 'package:pavel_vault/src/core/vault/markdown_fences.dart';
import 'package:pavel_vault/src/shared/obsidian_markdown_view.dart';

void main() {
  test('quoted shared links and tasks never enter the vault index', () {
    const source =
        '~~~~text\n- [ ] fake #hidden [[Secret]]\n~~~~\n- [ ] real [[Public]]';
    final note = ObsidianParser().parse(
      VaultDocument(
        path: 'Inbox/shared.md',
        bytes: Uint8List.fromList(utf8.encode(source)),
        modifiedAt: DateTime(2026, 12, 23),
      ),
    );
    expect(note.links.single.target, 'Public');
    expect(note.tasks.single.text, 'real [[Public]]');
    expect(note.tasks.single.line, 3);
    expect(note.tags, isEmpty);
  });

  test('shared text fence keeps inner Dataview and wiki text inert', () {
    const source =
        '~~~~text\n```dataviewjs\ndv.pages()\n```\n![[hidden.png]]\n~~~~\n';
    final fences = markdownFences(source);
    expect(fences, hasLength(1));
    expect(fences.single.isDataview, isFalse);
    expect(convertObsidianMarkdown(source), source);
  });
  test('only closed standalone Dataview blocks get native rendering', () {
    const source = 'Before\n```dataview\nLIST\n```\nAfter [[Note]]';
    final block = markdownFences(source).single;
    expect(block.isDataview, isTrue);
    expect(block.body, 'LIST\n');
    expect(
      convertObsidianMarkdown(source),
      contains('Интерактивный блок Obsidian'),
    );
    expect(convertObsidianMarkdown(source), contains('[Note](vault:Note)'));
    expect(markdownFences('```dataview\nLIST').single.isDataview, isFalse);
  });
}
