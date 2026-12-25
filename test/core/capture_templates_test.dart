import 'package:flutter_test/flutter_test.dart';
import 'package:pavel_vault/src/core/markdown/obsidian_parser.dart';
import 'package:pavel_vault/src/core/vault/vault_models.dart';
import 'package:pavel_vault/src/features/quick_capture/capture_templates.dart';

void main(){
  final parser=ObsidianParser(),at=DateTime(2026,12,25,9,7);
  ParsedNote note(String path,String source)=>parser.parse(VaultDocument(path:path,bytes:parser.encode(source),modifiedAt:at));

  test('static templates are local, render supported placeholders once, omit YAML and duplicate title, preserve draft',(){
    final opts=quickTemplateChoices([
      note('Templates/Meeting.md','---\ntags: [private-template-tag]\n---\n# {{title}}\n\n## Plan\n{{title}} | {{date}} | {{time}}'),
      note('Notes/Other.md','## Not a template'),
    ],title:'A *B*',at:at);
    expect(opts,hasLength(1));
    expect(opts.single.available,isTrue);
    expect(opts.single.body,'## Plan\nA \\*B\\* | 2026-12-25 | 09:07');
    expect(opts.single.body,isNot(contains('private-template-tag')));
    expect(appendQuickTemplate('Existing  \n',opts.single.body),'Existing  \n\n${opts.single.body}');
    expect(appendQuickTemplate('Existing\n\n',opts.single.body),'Existing\n\n${opts.single.body}');
  });

  test('dynamic, unknown, malformed and ambiguous templates are not applied',(){
    final tick=String.fromCharCode(96);
    final opts=quickTemplateChoices([
      note('Templates/Templater.md','<%* tp.file.rename("test") %>'),
      note('Templates/Dataview.md','${tick*3}dataviewjs\ncode\n${tick*3}'),
      note('Templates/Unknown.md','{{date:YYYY-MM-DD}}'),
      note('Templates/BadYaml.md','---\ninvalid: [\n---\nBody'),
      note('Templates/Private.md','---\ntags: [secret]\n---\nBody'),
      note('Templates/A.md','Body'),note('templates/a.md','Other'),
      note('Templates/Embed.md','![[Other]]'),
      note('Templates/Inline.md',tick+r'$=x'+tick),
    ],title:'Example',at:at);
    expect(opts.any((item)=>item.name=='Private'),isFalse);
    expect(opts,hasLength(8));
    expect(opts.every((item)=>!item.available),isTrue);
  });
}
