import 'package:flutter_test/flutter_test.dart';
import 'package:pavel_vault/src/core/markdown/markdown_outline.dart';

void main(){
  test('CRLF, duplicate headings, YAML and fences preserve exact UTF-16 offsets',(){
    final source='---\r\ntags: [demo]\r\n# Hidden YAML\r\n---\r\n# Visible ###\r\n\r\n😀 prose\r\n\r\n```md\r\n## Hidden code\r\n```\r\n\r\n## Repeat\r\n\r\nA Setext\r\nSecond line\r\n====\r\n\r\n## Repeat\r\n~~~text\r\n# Hidden till EOF';
    final rows=markdownOutline(source);
    expect(rows.map((h)=>h.title),['Visible','Repeat','A Setext Second line','Repeat']);
    expect(rows.map((h)=>h.level),[1,2,1,2]);
    expect(rows.map((h)=>h.offset),[
      source.indexOf('# Visible'),source.indexOf('## Repeat'),source.indexOf('A Setext'),source.lastIndexOf('## Repeat'),
    ]);
    for(final h in rows){
      expect(h.line,source.substring(0,h.offset).split('\r\n').length);
    }
  });
  test('standalone comments, indented code, empty headings and invalid markers are not headings',(){
    const source='<!--\n# Hidden\n-->\n\n%%\n# Hidden in Obsidian comment\n%%\n\n    # Indented\n\n#not-heading\n\n### ###\n\nOrdinary\n---\n\n# Real\n';
    final rows=markdownOutline(source);
    expect(rows.map((h)=>h.title),['Ordinary','Real']);
    expect(rows.map((h)=>h.level),[2,1]);
    expect(markdownOutline('---\n# incomplete YAML'),isEmpty);
    expect(markdownOutline('---\n---\n# Empty YAML').single.title,'Empty YAML');
  });
}
