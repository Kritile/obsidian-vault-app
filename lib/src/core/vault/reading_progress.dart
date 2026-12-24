import 'vault_models.dart';

const readingProgressAction = 'Прогресс чтения';
const _readingJournalFolder = 'Resources/Журнал действий/';
const _booksFolder = 'Areas/Книги/';

class ReadingProgressRecord {
  const ReadingProgressRecord({
    required this.targetPath,
    required this.sourcePath,
    required this.currentPage,
    required this.totalPages,
    required this.occurredAt,
    required this.createdAt,
    required this.comment,
  });
  final String targetPath, sourcePath, comment;
  final int currentPage;
  final int? totalPages;
  final DateTime occurredAt, createdAt;
  double? get fraction => totalPages == null ? null : currentPage / totalPages!;
}

bool validReadingPages(int currentPage, int? totalPages) =>
    currentPage >= 0 && currentPage <= 10000000 &&
    (totalPages == null || (totalPages >= 1 && totalPages <= 10000000 &&
      currentPage <= totalPages));

bool _isBookPath(String path) =>
    path.startsWith(_booksFolder) && path.toLowerCase().endsWith('.md') &&
    !path.contains('\\') && !path.codeUnits.any((unit) => unit < 32 || unit == 127) &&
    path.split('/').every((part) => part.isNotEmpty && part != '.' && part != '..');

DateTime? _readingTime(Object? value) {
  if (value is! String) return null;
  final match = RegExp(r'^([0-9]{4})-([0-9]{2})-([0-9]{2})[T ]([0-9]{2}):([0-9]{2})(?::([0-9]{2})(?:\.[0-9]+)?)?(?:Z|[+-][0-9]{2}:?[0-9]{2})?$').firstMatch(value);
  if (match == null) return null;
  final year=int.parse(match[1]!), month=int.parse(match[2]!), day=int.parse(match[3]!);
  final valid=DateTime.utc(year,month,day);
  if (year < 1900 || valid.year != year || valid.month != month || valid.day != day ||
      int.parse(match[4]!) > 23 || int.parse(match[5]!) > 59 ||
      (match[6] != null && int.parse(match[6]!) > 59)) {
    return null;
  }
  return DateTime.tryParse(value);
}

ReadingProgressRecord? parseReadingProgress(ParsedNote note) {
  final f=note.frontmatter;
  if (!note.document.path.startsWith(_readingJournalFolder) ||
      f['type']!='vault-action' || f['section']!='books' || f['action']!=readingProgressAction) {
    return null;
  }
  final target=f['target_path'], page=f['current_page'], total=f['total_pages'];
  final when=_readingTime(f['occurred_at']);
  final totalPages=total is int ? total : null;
  if (target is! String || !_isBookPath(target) || page is! int ||
      (total != null && total is! int) || when==null ||
      !validReadingPages(page,totalPages)) {
    return null;
  }
  final created=_readingTime(f['created']) ?? when;
  return ReadingProgressRecord(targetPath:target,sourcePath:note.document.path,
    currentPage:page,totalPages:totalPages,occurredAt:when,createdAt:created,
    comment:f['comment'] is String ? f['comment'] as String : '');
}

int _compare(ReadingProgressRecord a, ReadingProgressRecord b) {
  final byTime=a.occurredAt.compareTo(b.occurredAt);
  if (byTime != 0) return byTime;
  final byCreated=a.createdAt.compareTo(b.createdAt);
  return byCreated != 0 ? byCreated : a.sourcePath.compareTo(b.sourcePath);
}

Map<String,ReadingProgressRecord> latestReadingProgress(Iterable<ParsedNote> notes, DateTime now) {
  final result=<String,ReadingProgressRecord>{};
  for(final note in notes) {
    final record=parseReadingProgress(note);
    if (record==null || record.occurredAt.isAfter(now)) continue;
    final old=result[record.targetPath];
    if (old==null || _compare(record,old)>0) result[record.targetPath]=record;
  }
  return Map.unmodifiable(result);
}

String readingProgressDetail(ReadingProgressRecord record) {
  final total=record.totalPages==null?'':' / ${record.totalPages}';
  final comment=record.comment.trim();
  return 'Стр. ${record.currentPage}$total${comment.isEmpty ? '' : ' · $comment'}';
}

/// The shelf lists records for extant, exact book paths only. A complete
/// page count or explicit "read/paused" status is never offered to resume.
List<({ParsedNote note,ReadingProgressRecord progress})> recentUnfinishedBooks(
  Iterable<ParsedNote> books,Map<String,ReadingProgressRecord> records,
  {Set<String> excludedPaths=const {},int limit=3}){
  final items=<({ParsedNote note,ReadingProgressRecord progress})>[];
  for(final note in books){
    final path=note.document.path,progress=records[path];
    if(progress==null||excludedPaths.contains(path)||!_isBookPath(path))continue;
    if(progress.totalPages!=null&&progress.currentPage>=progress.totalPages!)continue;
    items.add((note:note,progress:progress));
  }
  items.sort((a,b){
    final time=b.progress.occurredAt.compareTo(a.progress.occurredAt);
    return time!=0?time:a.note.document.path.compareTo(b.note.document.path);
  });
  return items.take(limit.clamp(0,20)).toList(growable:false);
}
