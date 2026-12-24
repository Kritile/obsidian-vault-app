import 'dart:convert';

import 'sync_models.dart';
import '../vault/life_hub.dart';

class ConflictReview {
  const ConflictReview({required this.textEditable, this.localText, this.remoteText, this.baseText, this.suggestedText});
  final bool textEditable;
  final String? localText, remoteText, baseText, suggestedText;
}

ConflictReview inspectConflict(SyncConflict conflict) {
  if (conflict.localMissing || conflict.remoteMissing) {
    return const ConflictReview(textEditable: false);
  }
  final lower = conflict.path.toLowerCase();
  const extensions = ['.md','.base','.txt','.csv','.tsv','.json','.yaml','.yml',
    '.xml','.svg','.js','.css','.html','.canvas'];
  if (!extensions.any(lower.endsWith)) {
    return const ConflictReview(textEditable: false);
  }
  final local = _strictText(conflict.local);
  final remote = _strictText(conflict.remote);
  if (local == null || remote == null) {
    return const ConflictReview(textEditable: false);
  }
  final base = conflict.base == null ? null : _strictText(conflict.base!);
  final suggestion = conflict.path == careJournalPath && base != null
      ? suggestAppendOnlyCareMerge(base, local, remote)
      : null;
  return ConflictReview(
    textEditable: true,
    localText: local,
    remoteText: remote,
    baseText: base,
    suggestedText: suggestion,
  );
}

String? _strictText(List<int> source) {
  try {
    var value = utf8.decode(source);
    if (value.codeUnits.contains(0)) return null;
    // Keep an existing UTF-8 BOM if the decoder consumed it.
    if (source.length >= 3 && source[0] == 0xef && source[1] == 0xbb &&
        source[2] == 0xbf && !value.startsWith('\ufeff')) {
      value = '\ufeff$value';
    }
    return value;
  } on FormatException {
    return null;
  }
}
