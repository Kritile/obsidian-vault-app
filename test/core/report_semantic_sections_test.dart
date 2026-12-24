import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:pavel_vault/src/core/markdown/obsidian_parser.dart';
import 'package:pavel_vault/src/core/markdown/work_entry_codec.dart';
import 'package:pavel_vault/src/core/vault/vault_index.dart';
import 'package:pavel_vault/src/core/vault/vault_models.dart';
import 'package:pavel_vault/src/core/vault/period_report_data.dart';

void main() {
  setUpAll(()=>initializeDateFormatting('ru'));
  final parser=ObsidianParser();
  final day=DateTime(2026,7,21);
  final period=ReportPeriod(start:DateTime(2026,7),end:DateTime(2026,7,31),type:'monthly');
  VaultDocument doc(String body)=>VaultDocument(
    path:'Daily/21 July 2026.md',modifiedAt:day,
    bytes:parser.encode('---\ncreated: 2026-07-21\n---\n$body'));
  test('work entries in the final section are retained',(){
    final index=VaultIndex(parser,WorkEntryCodec())..rebuild([
      doc('## Что было сделано\n- Реальная работа - 2ч - #Project')]);
    final results=index.workEntries(period);
    expect(results,hasLength(1));
    expect(results.single.hours,2);
    expect(results.single.description,'Реальная работа');
  });
  test('ignore sample bullets and heading inside fenced report section',(){
    final body='## Что было сделано\n- Реальная работа - 2ч - #Project\n~~~md\n'
      '## Привычки\n- Пример - 100ч\n~~~\n- Вторая работа - 1ч\n## Завтра\n- Не выполнено - 5ч';
    final document=doc(body);
    final index=VaultIndex(parser,WorkEntryCodec())..rebuild([document]);
    expect(index.workEntries(period).map((entry)=>entry.hours),[2,1]);
    final report=const PeriodReportDataBuilder().build([parser.parse(document)],period);
    expect(report.doneItems.map((item)=>item.text),[
      'Реальная работа - 2ч - #Project','Вторая работа - 1ч']);
  });
  test('fenced heading cannot turn a normal task into a habit',(){
    final document=doc('## Задачи\n~~~md\n## Привычки\n~~~\n- [x] Реальная задача');
    final report=const PeriodReportDataBuilder().build([parser.parse(document)],period);
    expect(report.habits,isEmpty);
    // Daily checkboxes are deliberately not part of project task totals.
    expect(parser.parse(document).tasks.single.text,'Реальная задача');
    expect(report.tasks,isEmpty);
  });
}
