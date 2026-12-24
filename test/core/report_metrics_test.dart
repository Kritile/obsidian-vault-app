import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:pavel_vault/src/core/markdown/obsidian_parser.dart';
import 'package:pavel_vault/src/core/vault/period_report_data.dart';
import 'package:pavel_vault/src/core/vault/report_layout.dart';
import 'package:pavel_vault/src/core/vault/report_metrics.dart';
import 'package:pavel_vault/src/core/vault/vault_models.dart';

void main(){
  final parser=ObsidianParser();
  final period=ReportPeriod(start:DateTime(2026,7,1),end:DateTime(2026,7,31,23,59),type:'monthly');
  final training=parser.parse(VaultDocument(path:'Areas/Health/Traning/2026-07-19/bike.md',
    modifiedAt:DateTime(2026,7,19),bytes:parser.encode('''---
date: 2026-07-19
type: training-log
sport: [Велосипед]
metrics:
  duration: 45
  avg_hr: 132
assessment:
  load: 48
---
# Тренировка
''')));
  late PeriodReportData data;
  setUpAll(()async{
    await initializeDateFormatting('ru');
    data=const PeriodReportDataBuilder().build([training],period);
  });

  test('dashboard and report core use real flattened training fields and source notes',(){
    const block=ReportBlockDefinition(id:'training',title:'Pulse',kind:'custom',source:ReportDataSource.training,
      valueField:'avg_hr',aggregation:ReportAggregation.average,
      filters:[ReportFilter(field:'sport',operator:'equals',value:'велосипед'),
        ReportFilter(field:'avg_hr',operator:'notEmpty')]);
    final rows=prepareReportRows(data,block);
    expect(rows.single['_note'],same(training));
    expect(aggregateReportRows(rows,block),132);
    expect(missingReportRows(rows,block),0);
  });

  test('missing numbers are excluded from comparisons, finite zero remains measured',(){
    const block=ReportBlockDefinition(id:'n',title:'Metric',kind:'custom',source:ReportDataSource.training,
      valueField:'not-recorded',aggregation:ReportAggregation.minimum,
      filters:[ReportFilter(field:'not-recorded',operator:'less',value:1)]);
    expect(prepareReportRows(data,block),isEmpty);
    expect(aggregateReportRows([{'not-recorded':double.nan},{'not-recorded':0}],block),0);
    expect(aggregateReportRows([{'not-recorded':double.infinity},{'not-recorded':null}],block),isNull);
    expect(aggregateReportRows([{'not-recorded':'45 мин'},{'not-recorded':'2026-07-19'}],block),45);
    expect(aggregateReportRows([{'not-recorded':'not measured 12'}],block),isNull);
  });

  test('explicit count on an empty set is zero but numeric aggregates have no data',(){
    const count=ReportBlockDefinition(id:'count',title:'Count',kind:'custom');
    expect(aggregateReportRows([],count),0);
    final numeric=count.copyWith(aggregation:ReportAggregation.sum,valueField:'steps');
    expect(aggregateReportRows([],numeric),isNull);
    expect(evaluateReportMetric(numeric,0,null),0);
  });
}
