import 'period_report_data.dart';
import 'report_layout.dart';
import 'vault_models.dart';

/// Shared numeric semantics for the dashboard and all custom report views.
List<Map<String,Object?>> prepareReportRows(PeriodReportData data,ReportBlockDefinition block)=>
    _sourceRows(data,block.source??ReportDataSource.daily)
      .where((row)=>block.filters.every((filter)=>_matches(row,filter)))
      .map((row){
        final formula=block.rowFormula?.trim();
        if(formula==null||formula.isEmpty)return row;
        try { return {...row,'_formula':ReportFormula(formula).evaluate(row)}; }
        on FormatException { return {...row,'_formula':null}; }
      }).toList(growable:false);

String? _valueField(ReportBlockDefinition block)=>
    block.rowFormula?.trim().isNotEmpty==true?'_formula':block.valueField;

double? aggregateReportRows(List<Map<String,Object?>> rows,ReportBlockDefinition block){
  if(block.aggregation==ReportAggregation.count)return rows.length.toDouble();
  final field=_valueField(block);
  final values=rows.map((row)=>_number(row[field])).whereType<double>().toList(growable:false);
  if(values.isEmpty)return null;
  final sum=values.fold<double>(0,(total,item)=>total+item);
  return switch(block.aggregation){
    ReportAggregation.sum=>sum,
    ReportAggregation.average=>sum/values.length,
    ReportAggregation.minimum=>values.reduce((a,b)=>a<b?a:b),
    ReportAggregation.maximum=>values.reduce((a,b)=>a>b?a:b),
    ReportAggregation.count=>rows.length.toDouble(),
  };
}

int missingReportRows(List<Map<String,Object?>> rows,ReportBlockDefinition block)=>
    rows.where((row)=>block.requiredFields.any((field)=>row[field]==null||row[field].toString().trim().isEmpty)||
      (block.aggregation!=ReportAggregation.count&&_number(row[_valueField(block)])==null)).length;

/// Do not invent a comparison or calculate a delta from an absent measurement.
/// Row formula syntax/explicit coalesce behavior is unchanged.
double? evaluateReportMetric(ReportBlockDefinition block,double? value,double? previous){
  if(value==null)return null;
  final formula=block.metricFormula?.trim();
  if(formula==null||formula.isEmpty)return value;
  final referencesComparison=RegExp(r'\b(?:previous|delta)\b').hasMatch(formula);
  if(previous==null&&referencesComparison)return null;
  try {
    return ReportFormula(formula).evaluate({
      'value':value,'previous':previous,'delta':previous==null?null:value-previous,
    });
  } on FormatException { return value; }
}

bool _matches(Map<String,Object?> row,ReportFilter filter){
  final actual=row[filter.field],expected=filter.value;
  final a=_number(actual),b=_number(expected);
  final left=actual?.toString().toLowerCase(),right=expected?.toString().toLowerCase();
  return switch(filter.operator){
    'notEquals'=>left!=right,
    'contains'=>left!=null&&right!=null&&left.contains(right),
    'greater'=>a!=null&&b!=null&&a>b,
    'less'=>a!=null&&b!=null&&a<b,
    'notEmpty'=>actual!=null&&actual.toString().trim().isNotEmpty,
    _=>left==right,
  };
}

double? _number(Object? raw){
  if(raw is num)return raw.isFinite?raw.toDouble():null;
  final source=raw?.toString().trim()??'';
  final direct=double.tryParse(source.replaceAll(',','.'));
  if(direct!=null)return direct.isFinite?direct:null;
  // Retain numeric labels with units (e.g. '45 мин'), not arbitrary text or dates.
  final unit=RegExp(r'^(-?\d+(?:[.,]\d+)?)\s*[\p{L}%°/]+(?:\s+[\p{L}%°/]+)*
}

Map<String,Object?> _map(Object? raw)=>raw is Map?Map<String,Object?>.from(raw):const {};

List<Map<String, Object?>> _sourceRows(
  PeriodReportData data,
  ReportDataSource source,
) => switch (source) {
  ReportDataSource.daily =>
    data.dailies
        .map(
          (item) => <String, Object?>{
            'date': item.dateInfo.date,
            'title': item.note.title,
            'steps': item.steps,
            'sleep': item.sleep,
            'calories': item.calories,
            'done': item.doneCount,
            '_note': item.note,
          },
        )
        .toList(),
  ReportDataSource.training => data.trainings.map((item) {
    final metrics = _map(item.note.frontmatter['metrics']);
    final assessment = _map(item.note.frontmatter['assessment']);
    return <String, Object?>{
      ...item.note.frontmatter,
      ...metrics,
      ...assessment,
      'date': item.dateInfo.date,
      'title': item.note.title,
      'sport': _sportName(item.note),
      '_note': item.note,
    };
  }).toList(),
  ReportDataSource.task =>
    data.tasks
        .map(
          (item) => <String, Object?>{
            'date': item.dateInfo.date,
            'title': item.name,
            'completed': item.completed,
            'project': item.projects.join(', '),
            'hours': item.hours,
            'kind': item.kind,
            '_note': item.note,
          },
        )
        .toList(),
  ReportDataSource.note =>
    data.notes
        .map(
          (item) => <String, Object?>{
            'date': item.dateInfo.date,
            'title': item.note.title,
            'area': item.area,
            'date_source': item.dateInfo.source,
            '_note': item.note,
          },
        )
        .toList(),
  ReportDataSource.habit =>
    data.habits
        .map(
          (item) => <String, Object?>{
            'date': item.date,
            'title': item.name,
            'name': item.name,
            'completed': item.completed,
          },
        )
        .toList(),
  ReportDataSource.done =>
    data.doneItems
        .map(
          (item) => <String, Object?>{
            'date': item.date,
            'title': item.text,
            'text': item.text,
            '_note': item.note,
          },
        )
        .toList(),
};

String _sportName(ParsedNote note) {
  final sport = note.frontmatter['sport'];
  if (sport is List && sport.isNotEmpty) return sport.first.toString();
  const names = {
    'rowing': 'Гребной тренажёр',
    'bike': 'Велосипед',
    'rope': 'Скакалка',
    'tennis': 'Настольный теннис',
  };
  final key = note.frontmatter['sport_key']?.toString();
  return names[key] ?? key ?? 'Тренировка';
}

,unicode:true).firstMatch(source);
  final value=unit==null?null:double.tryParse(unit[1]!.replaceAll(',','.'));
  return value!=null&&value.isFinite?value:null;
}

Map<String,Object?> _map(Object? raw)=>raw is Map?Map<String,Object?>.from(raw):const {};

List<Map<String, Object?>> _sourceRows(
  PeriodReportData data,
  ReportDataSource source,
) => switch (source) {
  ReportDataSource.daily =>
    data.dailies
        .map(
          (item) => <String, Object?>{
            'date': item.dateInfo.date,
            'title': item.note.title,
            'steps': item.steps,
            'sleep': item.sleep,
            'calories': item.calories,
            'done': item.doneCount,
            '_note': item.note,
          },
        )
        .toList(),
  ReportDataSource.training => data.trainings.map((item) {
    final metrics = _map(item.note.frontmatter['metrics']);
    final assessment = _map(item.note.frontmatter['assessment']);
    return <String, Object?>{
      ...item.note.frontmatter,
      ...metrics,
      ...assessment,
      'date': item.dateInfo.date,
      'title': item.note.title,
      'sport': _sportName(item.note),
      '_note': item.note,
    };
  }).toList(),
  ReportDataSource.task =>
    data.tasks
        .map(
          (item) => <String, Object?>{
            'date': item.dateInfo.date,
            'title': item.name,
            'completed': item.completed,
            'project': item.projects.join(', '),
            'hours': item.hours,
            'kind': item.kind,
            '_note': item.note,
          },
        )
        .toList(),
  ReportDataSource.note =>
    data.notes
        .map(
          (item) => <String, Object?>{
            'date': item.dateInfo.date,
            'title': item.note.title,
            'area': item.area,
            'date_source': item.dateInfo.source,
            '_note': item.note,
          },
        )
        .toList(),
  ReportDataSource.habit =>
    data.habits
        .map(
          (item) => <String, Object?>{
            'date': item.date,
            'title': item.name,
            'name': item.name,
            'completed': item.completed,
          },
        )
        .toList(),
  ReportDataSource.done =>
    data.doneItems
        .map(
          (item) => <String, Object?>{
            'date': item.date,
            'title': item.text,
            'text': item.text,
            '_note': item.note,
          },
        )
        .toList(),
};

String _sportName(ParsedNote note) {
  final sport = note.frontmatter['sport'];
  if (sport is List && sport.isNotEmpty) return sport.first.toString();
  const names = {
    'rowing': 'Гребной тренажёр',
    'bike': 'Велосипед',
    'rope': 'Скакалка',
    'tennis': 'Настольный теннис',
  };
  final key = note.frontmatter['sport_key']?.toString();
  return names[key] ?? key ?? 'Тренировка';
}

