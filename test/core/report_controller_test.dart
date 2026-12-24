import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:pavel_vault/src/app/report_controller.dart';
import 'package:pavel_vault/src/app/sync_controller.dart';
import 'package:pavel_vault/src/app/vault_controller.dart';
import 'package:pavel_vault/src/core/crypto/encrypted_object_store.dart';
import 'package:pavel_vault/src/core/vault/report_layout.dart';
import 'package:pavel_vault/src/core/vault/vault_models.dart';

void main() {
  setUpAll(() => initializeDateFormatting('ru'));

  test('comparison periods preserve duration and support previous year', () {
    final controller = ReportController(VaultController());
    final july = ReportPeriod(
      start: DateTime(2026, 7, 1),
      end: DateTime(2026, 7, 31, 23, 59, 59),
      type: 'monthly',
    );

    final previous = controller.comparisonPeriod(
      july,
      ReportComparison.previousPeriod,
    );
    final year = controller.comparisonPeriod(
      july,
      ReportComparison.previousYear,
    );

    expect(previous.end, july.start.subtract(const Duration(milliseconds: 1)));
    expect(previous.start, DateTime(2026, 6, 1));
    expect(year.start, DateTime(2025, 7, 1));
    expect(year.end.year, 2025);
  });

  test('numeric reports distinguish missing values, measured zero and missing comparison', () async {
    final root=await Directory.systemTemp.createTemp('vellum-metric-missing-');
    addTearDown(()=>root.delete(recursive:true));
    final vault=VaultController();
    await vault.initializeStoreForTesting(EncryptedObjectStore(rootDirectory:root));
    await vault.saveLocal('Daily/19 July 2026.md','---\ncreated: 2026-07-19\n---\n# Day');
    final controller=ReportController(vault);
    final period=ReportPeriod(start:DateTime(2026,7,1),end:DateTime(2026,7,31,23,59),type:'monthly');
    ReportBlockDefinition metric(ReportAggregation aggregation,{String? formula,ReportComparison compare=ReportComparison.none})=>
        ReportBlockDefinition(id:'steps',title:'Steps',kind:'custom',source:ReportDataSource.daily,
          valueField:'steps',aggregation:aggregation,metricFormula:formula,comparison:compare);
    for(final op in [ReportAggregation.sum,ReportAggregation.average,ReportAggregation.minimum,ReportAggregation.maximum]){
      final result=controller.evaluateMetric(metric(op),period);
      expect(result.value,isNull,reason:'missing steps must not become zero for $op');
      expect(result.missingRows,1);
    }
    expect(controller.evaluateMetric(metric(ReportAggregation.count),period).value,1);
    await vault.saveLocal('Daily/20 July 2026.md','---\ncreated: 2026-07-20\nstep: 0\n---\n# Day 2');
    final measured=controller.evaluateMetric(metric(ReportAggregation.average,compare:ReportComparison.previousPeriod),period);
    expect(measured.value,0);
    expect(measured.previous,isNull);
    expect(measured.missingRows,1);
    final delta=controller.evaluateMetric(metric(ReportAggregation.average,compare:ReportComparison.previousPeriod,formula:'value - previous'),period);
    expect(delta.value,isNull);
    final doubled=controller.evaluateMetric(metric(ReportAggregation.average,formula:'value * 2'),period);
    expect(doubled.value,0);
  });

  test('periodic report creation is idempotent', () async {
    final root = await Directory.systemTemp.createTemp('vellum-auto-reports-');
    addTearDown(() async {
      if (await root.exists()) await root.delete(recursive: true);
    });
    final vault = VaultController();
    await vault.initializeStoreForTesting(
      EncryptedObjectStore(rootDirectory: root),
    );
    final sync=SyncController(vault);sync.configure(null);addTearDown(sync.dispose);
    final controller=ReportController(vault,sync:sync);

    await controller.ensurePeriodicReports(now: DateTime(2026, 7, 22));
    final first = vault.index.notes
        .where((note) => note.type == VaultEntityType.periodReport)
        .length;
    await controller.ensurePeriodicReports(now: DateTime(2026, 7, 22));
    final second = vault.index.notes
        .where((note) => note.type == VaultEntityType.periodReport)
        .length;

    expect(first, 2);
    expect(second, first);
  });

  test('report layout exports as an open Markdown template', () async {
    final root=await Directory.systemTemp.createTemp('vellum-report-template-');
    addTearDown(()=>root.delete(recursive:true));
    final vault=VaultController();
    await vault.initializeStoreForTesting(EncryptedObjectStore(rootDirectory:root));
    final sync=SyncController(vault);sync.configure(null);addTearDown(sync.dispose);
    final controller=ReportController(vault,sync:sync);
    final path=await controller.exportTemplate('Рабочий отчёт');
    final source=(await vault.read(path))!.text;
    expect(path, 'Templates/Reports/Рабочий отчёт.md');
    expect(source, contains('type: report-template'));
    expect(source, contains('```vellum-report'));
    expect(source, contains('"version": 2'));
  });
}
