import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/vault/vault_models.dart';
import '../../core/vault/reading_progress.dart';

class BookProgressDraft {
  const BookProgressDraft(this.currentPage,this.totalPages,this.comment);
  final int currentPage;
  final int? totalPages;
  final String comment;
}
class BookProgressEditor extends StatelessWidget {
  const BookProgressEditor({required this.note,this.latest,super.key});
  final ParsedNote note;
  final ReadingProgressRecord? latest;
  @override
  Widget build(BuildContext context)=>const Text('Pending');
}
Future<void> showBookProgress(BuildContext context,WidgetRef ref,ParsedNote note,ReadingProgressRecord? latest) async=>throw UnimplementedError();
