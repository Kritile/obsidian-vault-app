import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pavel_vault/src/core/vault/life_hub.dart';
import 'package:pavel_vault/src/features/life_hub/life_log_export_dialog.dart';

void main() {
  testWidgets('explicit local export distinguishes visible and all filtered records and respects profile changes', (tester) async {
    final events=[
      LifeEvent(type:'care',title:'Visible entry',path:'Areas/A.md',date:DateTime(2026,12,24)),
      LifeEvent(type:'edit',title:'Other matching entry',path:'Areas/B.md',date:DateTime(2026,12,23)),
    ];
    final writes=<Uint8List>[];
    var current=true;
    await tester.binding.setSurfaceSize(const Size(240,720));
    addTearDown(()=>tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MaterialApp(home:Scaffold(body:Builder(builder:(context)=>
      FilledButton(onPressed:()=>showLifeLogExport(context,events,visibleCount:1,
        isCurrent:()=>current,save:(bytes) async {writes.add(bytes);return 'local.csv';}),
        child:const Text('Экспорт')),
    ))));
    Future<void> open() async {
      await tester.tap(find.text('Экспорт'));
      await tester.pumpAndSettle();
      expect(find.textContaining('CSV без шифрования'),findsOneWidget);
    }
    await open();
    await tester.tap(find.text('Отмена'));
    await tester.pumpAndSettle();
    expect(writes,isEmpty);
    await open();
    await tester.tap(find.text('Видимые (1)'));
    await tester.pumpAndSettle();
    expect(utf8.decode(writes.single),contains('Visible entry'));
    expect(utf8.decode(writes.single),isNot(contains('Other matching entry')));
    await open();
    await tester.tap(find.text('Все по фильтру (2)'));
    await tester.pumpAndSettle();
    expect(utf8.decode(writes.last),contains('Other matching entry'));
    await open();
    current=false;
    await tester.tap(find.text('Все по фильтру (2)'));
    await tester.pumpAndSettle();
    expect(writes,hasLength(2));
    expect(tester.takeException(),isNull);
  });
}
