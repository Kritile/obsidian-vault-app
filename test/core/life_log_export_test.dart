import 'package:flutter_test/flutter_test.dart';
import 'package:pavel_vault/src/core/vault/life_hub.dart';
import 'package:pavel_vault/src/core/vault/life_log_export.dart';

void main() {
  test('CSV preserves filtered ordering, date-only precision and quoted detail safely', () {
    final events=[
      LifeEvent(type:'care',title:'Вода проверена · A',path:'Areas/A.md',
        date:DateTime(2026,12,24,10,5),hasTime:true,detail:'Quote "x", line\nnext'),
      LifeEvent(type:'note',title:'=HYPERLINK("test")',path:'Areas/B.md',
        date:DateTime(2026,12,23),detail:'  +1'),
      LifeEvent(type:'edit',title:'Правка',path:'@file',
        date:DateTime(2026,12,22),detail:'\tdata'),
    ];
    final csv=lifeLogCsv(events);
    expect(csv,startsWith('date,time,type,title,path,detail\r\n'));
    expect(csv,contains('"2026-12-24","10:05","care","Вода проверена · A","Areas/A.md","Quote ""x"", line\nnext"'));
    expect(csv,contains('"2026-12-23","","note","\'=HYPERLINK(""test"")","Areas/B.md","\'  +1"'));
    expect(csv,contains('"2026-12-22","","edit","Правка","\'@file","\'\tdata"'));
    expect(csv.indexOf('2026-12-24'),lessThan(csv.indexOf('2026-12-23')));
    expect(lifeLogCsv([]),'date,time,type,title,path,detail');
  });
}
