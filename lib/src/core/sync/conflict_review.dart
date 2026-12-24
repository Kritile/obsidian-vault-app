import 'sync_models.dart';

class ConflictReview {
  const ConflictReview({required this.textEditable, this.localText, this.remoteText, this.baseText, this.suggestedText});
  final bool textEditable;
  final String? localText, remoteText, baseText, suggestedText;
}

ConflictReview inspectConflict(SyncConflict conflict) {
  throw UnimplementedError('Conflict review');
}
