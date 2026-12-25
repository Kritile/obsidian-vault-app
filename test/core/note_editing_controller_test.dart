import 'dart:typed_data';
import 'dart:async';
import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pavel_vault/src/core/crypto/encrypted_object_store.dart';
import 'package:pavel_vault/src/core/editor/note_editing_controller.dart';

void main() {
  test('literal search uses actual UTF-16 ranges, count, previous/next wrapping and shared replacement semantics',(){
    const source='İ😀 Needle . needle . NEEDLE';
    final editor=NoteEditingController(path:'note.md',source:source,baseHash:null,store:null);
    final first=source.indexOf('Needle'),second=source.indexOf('needle'),last=source.indexOf('NEEDLE');
    editor.text.selection=const TextSelection.collapsed(offset:0);
    final matches=editor.searchMatches('needle');
    expect(matches.map((range)=>range.start),[first,second,last]);
    expect(editor.findNext('needle'),first);
    expect(editor.searchCurrentIndex('needle'),1);
    expect(editor.findNext('needle'),second);
    expect(editor.findPrevious('needle'),first);
    expect(editor.findPrevious('needle'),last);
    expect(editor.text.selection.textInside(source),'NEEDLE');
    expect(editor.canUndo,isFalse);
    expect(editor.dirty,isFalse);
    expect(editor.replaceCurrent('needle','No',caseSensitive:true),isFalse);
    expect(editor.findNext('needle',caseSensitive:true),second);
    expect(editor.searchCurrentIndex('needle',caseSensitive:true),1);
    expect(editor.replaceAll('.',r'$1'),2);
    expect(editor.text.text,source.replaceAll('.',r'$1'));
    expect(editor.searchMatches('.'),isEmpty);
    editor.undo();
    expect(editor.text.text,source);
    expect(editor.searchMatches('.'),hasLength(2));
    editor.dispose();
  });

  test('match enumeration and replacement agree on non-overlapping literal occurrences',(){
    final editor=NoteEditingController(path:'note.md',source:'banana (x) (x)',baseHash:null,store:null);
    expect(editor.searchMatches('ana'),hasLength(1));
    expect(editor.replaceAll('ana','X'),1);
    expect(editor.text.text,'bXna (x) (x)');
    expect(editor.searchMatches('(x)'),hasLength(2));
    expect(editor.replaceAll('(x)',r'$2'),2);
    expect(editor.text.text,r'bXna $2 $2');
    editor.dispose();
  });
  test('caret navigation and finding text do not create undo or clear redo',(){
    final editor=NoteEditingController(path:'note.md',source:'# First\n# Second',baseHash:null,store:null);
    editor.text.selection=const TextSelection.collapsed(offset:8);
    expect(editor.canUndo,isFalse);
    expect(editor.dirty,isFalse);
    editor.text.text='# Changed\n# Second';
    expect(editor.canUndo,isTrue);
    editor.undo();
    expect(editor.text.text,'# First\n# Second');
    expect(editor.canRedo,isTrue);
    editor.text.selection=const TextSelection.collapsed(offset:2);
    expect(editor.canRedo,isTrue);
    expect(editor.findNext('Second'),10);
    expect(editor.canRedo,isTrue);
    editor.redo();
    expect(editor.text.text,'# Changed\n# Second');
    editor.dispose();
  });
  test('recovered draft retains old base revision when current note changed', () async {
    final store=_MemoryStore();
    final first=NoteEditingController(path:'Note.md',source:'# Old',baseHash:'old-hash',store:store);
    first.text.text='# Old draft';
    await first.saveDraft();
    first.dispose();
    final second=NoteEditingController(path:'Note.md',source:'# New remote',baseHash:'new-hash',store:store);
    await second.initialize();
    expect(second.recoveredIsStale,isTrue);
    second.recoverDraft();
    expect(second.baseHash,'old-hash');
    expect(second.text.text,'# Old draft');
    expect(second.dirty,isTrue);
    await second.saveDraft();
    second.dispose();
  });

  test('markSaved acknowledges exact submitted snapshot and retains edits during upload', () async {
    final store=_MemoryStore();
    final editor=NoteEditingController(path:'Note.md',source:'# Original',baseHash:'old',store:store);
    editor.text.text='# Submitted';
    editor.text.text='# Later unsaved edit';
    await editor.markSaved(source:'# Submitted',newBaseHash:'new');
    expect(editor.dirty,isTrue);
    expect(editor.baseHash,'new');
    final draft=jsonDecode(utf8.decode(store.values['__draft_v1__:Note.md']!)) as Map;
    expect(draft['source'],'# Later unsaved edit');
    expect(draft['baseHash'],'new');
    editor.dispose();
  });

  test('queued draft write cannot resurrect a draft after it was saved', () async {
    final store=_GatedStore();
    final editor=NoteEditingController(path:'Note.md',source:'# Original',baseHash:'old',store:store);
    editor.text.text='# Draft';
    final pending=editor.saveDraft();
    await store.started.future;
    final saving=editor.markSaved(source:'# Draft',newBaseHash:'new');
    await Future<void>.delayed(Duration.zero);
    store.gate.complete();
    await pending;await saving;
    expect(store.values.containsKey('__draft_v1__:Note.md'),isFalse);
    editor.dispose();
  });

  test('draft survives controller recreation and can be restored', () async {
    final store = _MemoryStore();
    final first = NoteEditingController(
      path: 'Notes/Test.md',
      source: '# Original',
      baseHash: 'base',
      store: store,
    );
    first.text.text = '# Draft';
    await first.saveDraft();
    first.dispose();

    final second = NoteEditingController(
      path: 'Notes/Test.md',
      source: '# Original',
      baseHash: 'base',
      store: store,
    );
    await second.initialize();
    expect(second.recoveredSource, '# Draft');
    second.recoverDraft();
    expect(second.text.text, '# Draft');
    await second.markSaved();
    expect(store.values.keys, isNot(contains('__draft_v1__:Notes/Test.md')));
    second.dispose();
  });

  test('undo, redo, search, replacement and completions update text', () {
    final editor = NoteEditingController(
      path: 'note.md',
      source: 'Alpha [[Pro',
      baseHash: null,
      store: null,
    );
    editor.text.selection = TextSelection.collapsed(
      offset: editor.text.text.length,
    );
    expect(editor.wikiQuery, 'Pro');
    editor.completeWiki('Projects/Test');
    expect(editor.text.text, 'Alpha [[Projects/Test]]');
    editor.undo();
    expect(editor.text.text, 'Alpha [[Pro');
    editor.redo();
    expect(editor.text.text, 'Alpha [[Projects/Test]]');
    expect(editor.findNext('alpha'), 0);
    expect(editor.replaceCurrent('alpha', 'Beta'), isTrue);
    expect(editor.text.text, startsWith('Beta'));
    editor.dispose();
  });
}

class _GatedStore extends _MemoryStore {
  final started=Completer<void>();
  final gate=Completer<void>();
  @override
  Future<void> write(String key,Uint8List clearBytes) async {
    if(!started.isCompleted) {started.complete();await gate.future;}
    await super.write(key,clearBytes);
  }
}

class _MemoryStore extends EncryptedObjectStore {
  final Map<String, Uint8List> values = {};

  @override
  Future<Uint8List?> read(String key) async => values[key];

  @override
  Future<void> write(String key, Uint8List clearBytes) async {
    values[key] = Uint8List.fromList(clearBytes);
  }

  @override
  Future<void> remove(String key) async {
    values.remove(key);
  }
}
