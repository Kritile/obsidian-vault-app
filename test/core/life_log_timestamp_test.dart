import 'package:flutter_test/flutter_test.dart';
import 'package:pavel_vault/src/core/markdown/obsidian_parser.dart';
import 'package:pavel_vault/src/core/vault/life_hub.dart';
import 'package:pavel_vault/src/core/vault/vault_models.dart';

void main(){
  final parser=ObsidianParser();
  ParsedNote event(String name,String date)=>parser.parse(VaultDocument(
    path:'$lifeEventsFolder/$name.md',modifiedAt:DateTime(2026,12,24),
    bytes:parser.encode('---\ntype: life-event\noccurred_at: "$date"\n---\n# $name\n')));
  test('impossible event dates and clock times are not shifted into other days',(){
    final events=lifeHistory([
      event('Invalid day','2026-02-31T12:00'),
      event('Invalid hour','2026-12-24T25:00'),
      event('Invalid minute','2026-12-24T12:99:00'),
      event('Valid offset','2026-12-24T07:00:00+03:00'),
      event('Valid date','29.02.2028'),
    ]);
    expect(events.map((e)=>e.title).toSet(),{'Valid offset','Valid date'});
    final timed=events.singleWhere((e)=>e.title=='Valid offset');
    expect(timed.hasTime,isTrue);
    expect(timed.date.toUtc(),DateTime.utc(2026,12,24,4));
    expect(events.singleWhere((e)=>e.title=='Valid date').hasTime,isFalse);
  });
}
