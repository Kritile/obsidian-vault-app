import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pavel_vault/src/core/editor/markdown_toolbar.dart';
TextEditingValue value(String text,int start,int end)=>TextEditingValue(text:text,
 selection:TextSelection(baseOffset:start,extentOffset:end));
void main(){
 test('selected text gets wrapped, remains selected, and toggles off',(){
   final initial=value('abc',0,3);
   final formatted=applyMarkdownEdit(initial,MarkdownEditAction.bold);
   expect(formatted.text,'**abc**');
   expect(formatted.selection.start,2);expect(formatted.selection.end,5);
   expect(applyMarkdownEdit(formatted,MarkdownEditAction.bold),initial);
 });
 test('caret inserts placeholders and supports Unicode code unit offsets',(){
   final initial=value('🐈',2,2);
   final formatted=applyMarkdownEdit(initial,MarkdownEditAction.wikiLink);
   expect(formatted.text,'🐈[[]]');
   expect(formatted.selection.start,4);
 });
 test('line commands apply to all selected lines without touching next line',(){
   final initial=value('one\ntwo\nthree',0,8);
   final bullets=applyMarkdownEdit(initial,MarkdownEditAction.bullet);
   expect(bullets.text,'- one\n- two\nthree');
   final restored=applyMarkdownEdit(bullets,MarkdownEditAction.bullet);
   expect(restored.text,initial.text);
 });
 test('checkbox toggle handles existing completed checkbox and trailing newline',(){
   final completed=value('- [x] done',10,10);
   expect(applyMarkdownEdit(completed,MarkdownEditAction.checkbox).text,'done');
   final empty=value('first\n',6,6);
   final toggled=applyMarkdownEdit(empty,MarkdownEditAction.checkbox);
   expect(toggled.text,'first\n- [ ] ');
   expect(toggled.selection.start,toggled.text.length);
 });
}
