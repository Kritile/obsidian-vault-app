import 'vault_models.dart';

const readingProgressAction = 'Прогресс чтения';
class ReadingProgressRecord {
  const ReadingProgressRecord({required this.targetPath,required this.sourcePath,
    required this.currentPage,required this.totalPages,required this.occurredAt,
    required this.createdAt,required this.comment});
  final String targetPath,sourcePath,comment;
  final int currentPage;
  final int? totalPages;
  final DateTime occurredAt,createdAt;
  double? get fraction => totalPages==null?null:currentPage/totalPages!;
}
bool validReadingPages(int currentPage,int? totalPages)=>throw UnimplementedError();
ReadingProgressRecord? parseReadingProgress(ParsedNote note)=>throw UnimplementedError();
Map<String,ReadingProgressRecord> latestReadingProgress(Iterable<ParsedNote> notes,DateTime now)=>throw UnimplementedError();
String readingProgressDetail(ReadingProgressRecord record)=>throw UnimplementedError();
