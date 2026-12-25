// Public named constructor arguments intentionally initialize private fields.
// ignore_for_file: prefer_initializing_formals

import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../crypto/encrypted_object_store.dart';

class NoteEditingController extends ChangeNotifier {
  NoteEditingController({
    required this.path,
    required String source,
    required String? baseHash,
    required EncryptedObjectStore? store,
  }) : text = TextEditingController(text: source),
       _savedSource = source,
       _baseHash = baseHash,
       _lastValue = TextEditingValue(text: source),
       _store = store {
    text.addListener(_changed);
  }

  final String path;
  String? _baseHash;
  String? get baseHash => _baseHash;
  String? _recoveredBaseHash;
  bool _disposed = false;
  static final _draftQueues = Expando<Map<String, Future<void>>>();
  final EncryptedObjectStore? _store;
  final TextEditingController text;
  final List<TextEditingValue> _undo = [];
  final List<TextEditingValue> _redo = [];
  late TextEditingValue _lastValue;
  String _savedSource;
  Timer? _draftTimer;
  bool _applying = false;
  String? recoveredSource;
  bool get recoveredIsStale => recoveredSource != null &&
      (_recoveredBaseHash == null || _recoveredBaseHash != _baseHash);
  String? _matchSource,_matchQuery;
  bool _matchCase=false;
  List<TextRange> _matchRanges=const [];

  String get _draftKey => '__draft_v1__:$path';
  bool get dirty => text.text != _savedSource;
  bool get canUndo => _undo.isNotEmpty;
  bool get canRedo => _redo.isNotEmpty;

  Future<void> initialize() async {
    final store = _store;
    if (store == null) return;
    await _draftQueues[store]?[_draftKey];
    final bytes = await store.read(_draftKey);
    if (bytes == null) return;
    try {
      final data = Map<String, Object?>.from(
        jsonDecode(utf8.decode(bytes)) as Map,
      );
      final draft = data['source']?.toString();
      if (draft != null && draft != _savedSource) {
        recoveredSource = draft;
        _recoveredBaseHash = data['baseHash'] is String ? data['baseHash'] as String : null;
      } else {
        await _queueDraft(() => store.remove(_draftKey));
      }
    } catch (_) {
      await _queueDraft(() => store.remove(_draftKey));
    }
  }

  void recoverDraft() {
    final source = recoveredSource;
    if (source == null) return;
    _baseHash = _recoveredBaseHash;
    replaceValue(TextEditingValue(text: source), recordUndo: true);
    recoveredSource = null;
  }

  void discardRecoveredDraft() {
    recoveredSource = null;
    final store = _store;
    if (store != null) unawaited(_queueDraft(() => store.remove(_draftKey)).catchError((Object _) {}));
  }

  void _changed() {
    if (_applying) return;
    final current = text.value;
    if (current == _lastValue) return;
    if(current.text==_lastValue.text){
      _lastValue=current;
      notifyListeners();
      return;
    }
    _undo.add(_lastValue);
    if (_undo.length > 100) _undo.removeAt(0);
    _redo.clear();
    _lastValue = current;
    _draftTimer?.cancel();
    _draftTimer = Timer(const Duration(milliseconds: 750), () => unawaited(saveDraft().catchError((Object _) {})));
    notifyListeners();
  }

  void replaceValue(TextEditingValue value, {bool recordUndo = true}) {
    final changed=value.text!=text.text;
    if (recordUndo&&changed) {
      _undo.add(text.value);
      if (_undo.length > 100) _undo.removeAt(0);
      _redo.clear();
    }
    _applying = true;
    text.value = value;
    _lastValue = value;
    _applying = false;
    if(changed){
      _draftTimer?.cancel();
      _draftTimer = Timer(const Duration(milliseconds: 750), () => unawaited(saveDraft().catchError((Object _) {})));
    }
    notifyListeners();
  }

  void undo() {
    if (_undo.isEmpty) return;
    final value = _undo.removeLast();
    _redo.add(text.value);
    replaceValue(value, recordUndo: false);
  }

  void redo() {
    if (_redo.isEmpty) return;
    final value = _redo.removeLast();
    _undo.add(text.value);
    replaceValue(value, recordUndo: false);
  }

  /// Literal, non-overlapping matches in the original UTF-16 source.
  /// Never derive source offsets from a lower-cased copy of Unicode text.
  List<TextRange> searchMatches(String query,{bool caseSensitive=false}){
    if(query.isEmpty)return const [];
    final source=text.text;
    if(_matchSource==source&&_matchQuery==query&&_matchCase==caseSensitive)return _matchRanges;
    final expression=RegExp(RegExp.escape(query),caseSensitive:caseSensitive,unicode:true);
    _matchRanges=List.unmodifiable(expression.allMatches(source)
        .map((match)=>TextRange(start:match.start,end:match.end)));
    _matchSource=source;_matchQuery=query;_matchCase=caseSensitive;
    return _matchRanges;
  }

  int _selectedMatch(List<TextRange> matches){
    final selection=text.selection;
    if(!selection.isValid||selection.isCollapsed)return -1;
    return matches.indexWhere((range)=>range.start==selection.start&&range.end==selection.end);
  }

  int searchCurrentIndex(String query,{bool caseSensitive=false})=>
      _selectedMatch(searchMatches(query,caseSensitive:caseSensitive))+1;

  int findNext(String query,{bool caseSensitive=false})=>
      _find(query,caseSensitive:caseSensitive,previous:false);

  int findPrevious(String query,{bool caseSensitive=false})=>
      _find(query,caseSensitive:caseSensitive,previous:true);

  int _find(String query,{required bool caseSensitive,required bool previous}){
    final matches=searchMatches(query,caseSensitive:caseSensitive);
    if(matches.isEmpty)return -1;
    final current=_selectedMatch(matches);
    final selection=text.selection;
    int index;
    if(current>=0){
      index=(current+(previous?-1:1)+matches.length)%matches.length;
    }else if(previous){
      index=selection.isValid?matches.lastIndexWhere((range)=>range.end<=selection.start):-1;
      if(index<0)index=matches.length-1;
    }else{
      index=selection.isValid?matches.indexWhere((range)=>range.start>=selection.end):-1;
      if(index<0)index=0;
    }
    final range=matches[index];
    text.selection=TextSelection(baseOffset:range.start,extentOffset:range.end);
    return range.start;
  }

  bool replaceCurrent(String query,String replacement,{bool caseSensitive=false}){
    final matches=searchMatches(query,caseSensitive:caseSensitive);
    final current=_selectedMatch(matches);
    if(current<0)return false;
    final range=matches[current];
    final source=text.text.replaceRange(range.start,range.end,replacement);
    replaceValue(TextEditingValue(text:source,selection:TextSelection.collapsed(offset:range.start+replacement.length)));
    return true;
  }

  int replaceAll(String query,String replacement,{bool caseSensitive=false}){
    final matches=searchMatches(query,caseSensitive:caseSensitive);
    if(matches.isEmpty)return 0;
    final source=text.text;
    final result=StringBuffer();
    var offset=0;
    for(final range in matches){
      result.write(source.substring(offset,range.start));
      result.write(replacement);
      offset=range.end;
    }
    result.write(source.substring(offset));
    replaceValue(TextEditingValue(text:result.toString()));
    return matches.length;
  }

  String? get wikiQuery {
    final offset = text.selection.baseOffset;
    if (offset < 0) return null;
    final before = text.text.substring(0, offset);
    final start = before.lastIndexOf('[[');
    if (start < 0 || before.lastIndexOf(']]') > start) return null;
    return before.substring(start + 2);
  }

  String? get tagQuery {
    final offset = text.selection.baseOffset;
    if (offset < 0) return null;
    final before = text.text.substring(0, offset);
    final match = RegExp(
      r'(?:^|\s)#([\p{L}\p{N}_/-]*)$',
      unicode: true,
    ).firstMatch(before);
    return match?.group(1);
  }

  void completeWiki(String target) => _replaceCurrentToken('[[', '$target]]');
  void completeTag(String tag) => _replaceCurrentToken('#', '$tag ');

  void _replaceCurrentToken(String marker, String replacement) {
    final offset = text.selection.baseOffset;
    final start = text.text.substring(0, offset).lastIndexOf(marker);
    if (start < 0) return;
    final source = text.text.replaceRange(
      start + marker.length,
      offset,
      replacement,
    );
    replaceValue(
      TextEditingValue(
        text: source,
        selection: TextSelection.collapsed(
          offset: start + marker.length + replacement.length,
        ),
      ),
    );
  }

  Future<void> _queueDraft(Future<void> Function() operation) {
    final store = _store;
    if (store == null) return Future<void>.value();
    final queues = _draftQueues[store] ??= {};
    final previous = queues[_draftKey] ?? Future<void>.value();
    final next = previous.catchError((Object _) {}).then((_) => operation());
    final tail = next.catchError((Object _) {});
    queues[_draftKey] = tail;
    unawaited(tail.whenComplete(() {
      if (identical(queues[_draftKey], tail)) queues.remove(_draftKey);
    }));
    return next;
  }

  Future<void> saveDraft() {
    final store = _store;
    if (!dirty || store == null) return Future<void>.value();
    final bytes = Uint8List.fromList(utf8.encode(jsonEncode({
      'formatVersion': 1,
      'path': path,
      'baseHash': baseHash,
      'source': text.text,
      'selection': text.selection.baseOffset,
      'updatedAt': DateTime.now().toUtc().toIso8601String(),
    })));
    return _queueDraft(() => store.write(_draftKey, bytes));
  }

  Future<void> markSaved({String? source, String? newBaseHash}) async {
    _savedSource = source ?? text.text;
    if (newBaseHash != null) _baseHash = newBaseHash;
    _draftTimer?.cancel();
    final store = _store;
    if (dirty) {
      await saveDraft();
    } else if (store != null) {
      await _queueDraft(() => store.remove(_draftKey));
    }
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _draftTimer?.cancel();
    if (dirty) unawaited(saveDraft().catchError((Object _) {}));
    text.removeListener(_changed);
    text.dispose();
    super.dispose();
  }
}
