import 'dart:convert';
import 'dart:typed_data';

import 'sync_run_summary.dart';

const safeSyncHistoryKey='__vellum_sync_history_v1__';

/// Bounded, strictly allowlisted data. Never retain a raw exception, host,
/// request body, file path, header value or credential.
abstract final class SyncHistoryCodec {
  static const limit=12;
  static const _methods={'PROPFIND','GET','PUT','DELETE','MOVE','MKCOL','HEAD','OPTIONS'};
  static String? _method(Object? value)=>value is String&&_methods.contains(value)?value:null;
  static String? _depth(Object? value)=>value=='0'||value=='1'?value as String:null;
  static int? _status(Object? value)=>value is int&&value>=100&&value<=599?value:null;
  static int _count(Object? value)=>value is int?value.clamp(0,1000000000):0;
  static int _elapsed(Object? value)=>value is int?value.clamp(0,604800000):0;
  static T? _enum<T extends Enum>(List<T> values,Object? name){
    for(final value in values){if(value.name==name)return value;}
    return null;
  }

  static Uint8List encode(List<SyncRunSummary> items)=>Uint8List.fromList(utf8.encode(jsonEncode([
    for(final item in items.take(limit)) {
      'start':item.startedAt.toUtc().toIso8601String(),
      'ms':_elapsed(item.elapsed.inMilliseconds),'outcome':item.outcome.name,
      'downloaded':_count(item.downloaded),'uploaded':_count(item.uploaded),
      'deferred':_count(item.deferred),'conflicts':_count(item.conflicts),
      'kind':item.errorKind?.name,'status':_status(item.httpStatus),
      'method':_method(item.method),'depth':_depth(item.depth),
    },
  ])));

  static List<SyncRunSummary> decode(Uint8List? bytes){
    if(bytes==null||bytes.length>32768)return const [];
    try {
      final raw=jsonDecode(utf8.decode(bytes));
      if(raw is! List)return const [];
      final rows=<SyncRunSummary>[];
      for(final item in raw.take(limit)){
        if(item is! Map)continue;
        final start=item['start'];
        final time=start is String&&start.endsWith('Z')?DateTime.tryParse(start):null;
        final outcome=_enum(SyncRunOutcome.values,item['outcome']);
        if(time==null||outcome==null||item['ms'] is! int)continue;
        rows.add(SyncRunSummary(startedAt:time.toUtc(),elapsed:Duration(milliseconds:_elapsed(item['ms'])),
          outcome:outcome,downloaded:_count(item['downloaded']),uploaded:_count(item['uploaded']),
          deferred:_count(item['deferred']),conflicts:_count(item['conflicts']),
          errorKind:_enum(SyncFailureKind.values,item['kind']),httpStatus:_status(item['status']),
          method:_method(item['method']),depth:_depth(item['depth'])));
      }
      return List.unmodifiable(rows);
    } catch(_) { return const []; }
  }
}
