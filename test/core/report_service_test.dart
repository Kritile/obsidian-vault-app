import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:pavel_vault/src/core/markdown/obsidian_parser.dart';
import 'package:pavel_vault/src/core/vault/period_report_data.dart';
import 'package:pavel_vault/src/core/vault/report_service.dart';
import 'package:pavel_vault/src/core/vault/vault_models.dart';

void main() {
  setUpAll(() => initializeDateFormatting('ru'));
  final parser = ObsidianParser();

  final training = parser.parse(
    VaultDocument(
      path: 'Areas/Health/Traning/2026-07-19/bike.md',
      bytes: parser.encode('''---
date: 2026-07-19
type: training-log
sport: [Велосипед]
metrics:
  duration: 45
  avg_hr: 132
  max_hr: 176
  calories: 410
  aerobic_te: 3,4
  anaerobic_te: 0,7
assessment:
  trimp: 54,2
  load: 48
  recovery_hours: 18
---
# Тренировка

## Анализ
Интенсивная аэробная тренировка.
'''),
      modifiedAt: DateTime.utc(2026, 7, 19),
    ),
  );
  final daily = parser.parse(
    VaultDocument(
      path: 'Daily/19 July 2026.md',
      bytes: parser.encode('''---
created: 2026-07-19
step: 12345
sleep: 7.5
calories: 620
---
# День
## Что было сделано
- Подготовлен экспорт
'''),
      modifiedAt: DateTime.utc(2026, 7, 19),
    ),
  );
  final period = ReportPeriod(
    start: DateTime(2026, 7, 1),
    end: DateTime(2026, 7, 31),
    type: 'monthly',
  );

  PeriodReportData reportData() =>
      const PeriodReportDataBuilder().build([daily, training], period);

  test('Markdown report includes daily and detailed training metrics', () {
    final markdown = ReportService().markdown(
      const [],
      period,
      trainings: [training],
      reportData: reportData(),
    );

    expect(
      markdown,
      contains('| 19.07.2026 | День | 12345.0 | 7.5 | 620.0 | 1 |'),
    );
    expect(markdown, contains('## 🏋️ Тренировки'));
    expect(
      markdown,
      contains(
        '| 19.07.2026 | Велосипед | 45 | 132 | 176 | 410 | 3,4 | 0,7 | 54,2 | 48 | 18 |',
      ),
    );
  });

  test('CSV contains health, aerobic and anaerobic export columns', () {
    final csv = ReportService().detailedCsv(
      const [],
      period,
      trainings: [training],
      reportData: reportData(),
    );

    expect(csv, contains('steps,sleep_hours,daily_calories'));
    expect(csv, contains('aerobic_te,anaerobic_te,trimp,load'));
    expect(csv, contains('"12345.0"'));
    expect(csv, contains('"3,4"'));
    expect(csv, contains('"0,7"'));
  });

  test('CSV never executes formula-like note text while genuine numeric values remain numbers', () {
    final csv=ReportService().detailedCsv([
      WorkEntry(description:'=HYPERLINK("test")',hours:-1.5,projects:['@project'],
        sourcePath:'-source.md',date:DateTime(2026,7,19)),
    ],period);
    expect(csv,contains('"\'=HYPERLINK(""test"")"'));
    expect(csv,contains('"\'@project"'));
    expect(csv,contains('"\'-source.md"'));
    expect(csv,contains('"-1.5"'));
    expect(csv,isNot(contains('"\'-1.5"')));
  });

  test('two concurrent CSV exports never overwrite existing report', () async {
    final folder=await Directory.systemTemp.createTemp('vellum-report-csv-');
    addTearDown(()=>folder.delete(recursive:true));
    final prior=File('${folder.path}/report-20260701-20260731.csv');
    await prior.writeAsString('original');
    final service=ReportService(chooseDirectory:(_)=>Future.value(folder.path));
    final paths=await Future.wait([
      service.exportCsv(const [],period),
      service.exportCsv(const [],period),
    ]);
    expect(await prior.readAsString(),'original');
    expect(paths.toSet(),hasLength(2));
    expect(paths, isNot(contains(prior.path)));
    for(final path in paths){
      expect(await File(path!).readAsString(),startsWith('record_type,'));
    }
  });

  test('PDF export retains previous document and writes a new PDF', () async {
    final folder=await Directory.systemTemp.createTemp('vellum-report-pdf-');
    addTearDown(()=>folder.delete(recursive:true));
    final prior=File('${folder.path}/report-20260701-20260731.pdf');
    await prior.writeAsString('original');
    final service=ReportService(chooseDirectory:(_)=>Future.value(folder.path));
    final path=await service.exportPdf(const [],period,reportData:reportData());
    expect(await prior.readAsString(),'original');
    expect(path,isNot(prior.path));
    expect(String.fromCharCodes((await File(path!).readAsBytes()).take(4)),'%PDF');
  });

  test('cancelled folder picker writes nothing', () async {
    final service=ReportService(chooseDirectory:(_)=>Future.value(null));
    expect(await service.exportCsv(const [],period),isNull);
    expect(await service.exportPdf(const [],period),isNull);
  });

  test('PDF with Cyrillic and detailed metrics is generated', () async {
    final bytes = await ReportService().buildPdf(
      const [],
      period,
      trainings: [training],
      reportData: reportData(),
    );

    expect(bytes, isNotEmpty);
    expect(String.fromCharCodes(bytes.take(4)), '%PDF');
  });
}
