import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:pavel_vault/src/core/markdown/obsidian_parser.dart';
import 'package:pavel_vault/src/core/vault/care_overview.dart';
import 'package:pavel_vault/src/core/vault/life_hub.dart';
import 'package:pavel_vault/src/core/vault/vault_models.dart';

ParsedNote specimen(String file, {bool plant = false}) {
  final folder = plant ? 'Areas/Растения' : 'Areas/Паукообразные/Животные';
  final type = plant ? 'plant' : 'specimen';
  return ObsidianParser().parse(VaultDocument(
    path: '$folder/$file.md',
    bytes: Uint8List.fromList(utf8.encode('---\ntype: $type\nid: $file\n---\n# $file')),
    modifiedAt: DateTime(2026,12,24),
  ));
}
LifeEvent event(ParsedNote note, String action, DateTime date, {String type='care'}) =>
    LifeEvent(type:type,title:'$action · ${note.title}',path:note.document.path,date:date);

void main() {
  test('care overview distinguishes offered and accepted food and missing records', () {
    final a=specimen('A'); final b=specimen('B'); final c=specimen('C');
    final date=DateTime(2026,12,24,1);
    final rows=careOverview(notes:[a,b,c],section:lifeSections.firstWhere((s)=>s.key=='arachnids'),
      events:[
        event(a,'Корм принят', DateTime(2026,12,23,23,59)),
        event(a,'Корм предложен', date),
        event(a,'Корм принят', DateTime(2026,12,25)),
        event(c,'Корм принят', DateTime(2026,12,20)),
        event(b,'Отказ от корма', date),
      ], action:'Корм принят',now:date);
    expect(rows.map((r)=>r.note.title), ['B','C','A']);
    expect(rows[0].last,isNull);
    expect(rows[0].daysSince,isNull);
    expect(rows[1].daysSince,4);
    expect(rows[2].daysSince,1);
    expect(rows[2].last?.title,'Корм принят · A');
  });

  test('plant overview includes only matching local collection actions and calendar day', () {
    final a=specimen('Plant',plant:true); final b=specimen('Spider');
    final now=DateTime(2026,12,24,23);
    final rows=careOverview(notes:[a,b],section:lifeSections.firstWhere((s)=>s.key=='plants'),
      events:[
        event(a,'Полил', DateTime(2026,12,22),type:'collection'),
        event(a,'Опрыскал',now,type:'collection'),
        event(a,'Полил',now,type:'event'),
        event(b,'Полил',now,type:'care'),
      ],action:'Полил',now:now);
    expect(rows.single.note.title,'Plant');
    expect(rows.single.daysSince,2);
  });
}
