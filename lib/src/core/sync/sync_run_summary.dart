enum SyncRunOutcome {completed, stopped, failed}
class SyncRunSummary {
  const SyncRunSummary({required this.startedAt,required this.elapsed,required this.outcome,
    this.downloaded=0,this.uploaded=0,this.deferred=0,this.conflicts=0,this.errorKind,this.httpStatus,this.method,this.depth});
  final DateTime startedAt;
  final Duration elapsed;
  final SyncRunOutcome outcome;
  final int downloaded,uploaded,deferred,conflicts;
  final String? errorKind,method,depth;
  final int? httpStatus;
  factory SyncRunSummary.failure(DateTime startedAt,Duration elapsed,Object error)=>SyncRunSummary(
    startedAt:startedAt,elapsed:elapsed,outcome:SyncRunOutcome.failed,errorKind:error.toString());
  String get safeText => 'Sync: ${outcome.name}\n${errorKind??''}';
}
