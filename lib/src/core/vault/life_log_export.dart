import 'life_hub.dart';
import 'spreadsheet_csv.dart';

/// Receives the caller's already-filtered snapshot in the displayed order.
/// Date-only events deliberately have an empty time column.
String lifeLogCsv(Iterable<LifeEvent> events) => [
  'date,time,type,title,path,detail',
  for (final event in events)
    [
      lifeDay(event.date.toLocal()),
      event.hasTime ? lifeLocalTime(event.date.toLocal()).substring(11) : '',
      event.type,
      event.title,
      event.path,
      event.detail,
    ].map(spreadsheetCsvCell).join(','),
].join('\r\n');
