import 'dart:typed_data';
import 'sync_run_summary.dart';

const safeSyncHistoryKey='__vellum_sync_history_v1__';

abstract final class SyncHistoryCodec {
  static Uint8List encode(List<SyncRunSummary> items)=>Uint8List(0);
  static List<SyncRunSummary> decode(Uint8List? bytes)=>const [];
}
