import 'dart:convert';
import 'dart:typed_data';

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:pavel_vault/src/app/providers.dart';
import 'package:pavel_vault/src/app/report_controller.dart';
import 'package:pavel_vault/src/app/vault_controller.dart';
import 'package:pavel_vault/src/core/vault/report_layout.dart';
import 'package:pavel_vault/src/core/vault/vault_models.dart';
import 'package:pavel_vault/src/features/reports/reports_screen.dart';

final period=ReportPeriod(start:DateTime(2026,7,1),end:DateTime(2026,7,31,23,59),type:'monthly');
VaultDocument daily(int day,String value)=>VaultDocument(
  path:'Daily/2026-07-$day.md',modifiedAt:DateTime(2026,7,day),
  bytes:Uint8List.fromList(utf8.encode('---\ncreated: 2026-07-$day\n$value---\n# Day $day\n')));

Future<void> showReport(WidgetTester tester,List<VaultDocument> docs,List<ReportBlockDefinition> blocks)async{
  final vault=VaultController();
  vault.index.rebuild(docs);
  final reports=ReportController(vault)..layout=ReportLayoutConfig(blocks:blocks);
  await tester.pumpWidget(ProviderScope(overrides:[
    reportControllerProvider.overrideWith((ref)=>reports),
  ],child:MaterialApp(home:Scaffold(body:PeriodReportView(period:period)))));
  await tester.pumpAndSettle();
}

void main(){
  setUpAll(()=>initializeDateFormatting('ru'));

  testWidgets('KPI displays missing sleep separately from measured zero steps on narrow screen',(tester)async{
    await tester.binding.setSurfaceSize(const Size(240,800));
    addTearDown(()=>tester.binding.setSurfaceSize(null));
    await showReport(tester,[daily(19,'step: 0\n')],const [
      ReportBlockDefinition(id:'sleep',title:'Sleep',kind:'custom',source:ReportDataSource.daily,
        visualization:ReportVisualization.kpi,valueField:'sleep',aggregation:ReportAggregation.average),
      ReportBlockDefinition(id:'steps',title:'Steps',kind:'custom',source:ReportDataSource.daily,
        visualization:ReportVisualization.kpi,valueField:'steps',aggregation:ReportAggregation.average),
    ]);
    expect(find.text('Нет данных'),findsOneWidget);
    expect(find.text('0'),findsOneWidget);
    expect(tester.takeException(),isNull);
  });

  testWidgets('line chart has an actual gap rather than a synthetic zero or interpolated line',(tester)async{
    await showReport(tester,[daily(19,'step: 2\n'),daily(20,''),daily(21,'step: 4\n')],const [
      ReportBlockDefinition(id:'line',title:'Steps',kind:'custom',source:ReportDataSource.daily,
        visualization:ReportVisualization.line,groupBy:'date',valueField:'steps',aggregation:ReportAggregation.average),
    ]);
    final chart=tester.widget<LineChart>(find.byType(LineChart));
    final spots=chart.data.lineBarsData.single.spots;
    expect(spots,contains(FlSpot.nullSpot));
    expect(spots.where((spot)=>!spot.isNull()).map((spot)=>spot.y).toSet(),{2.0,4.0});
    expect(tester.takeException(),isNull);
  });
}
