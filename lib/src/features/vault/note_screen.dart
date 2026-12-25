import 'dart:async';
import 'dart:convert';

import 'package:cryptography/cryptography.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

import '../../app/providers.dart';
import '../../core/crypto/encrypted_object_store.dart';
import '../../core/sync/attachment_policy.dart';
import '../../core/vault/vault_models.dart';
import '../../core/vault/workspace_navigation.dart';
import '../../core/vault/workspace_recent_history.dart';
import 'attachment_inspector_screen.dart';
import '../../core/editor/note_editing_controller.dart';
import '../../core/editor/markdown_toolbar.dart';
import '../../core/markdown/markdown_outline.dart';
import 'markdown_outline_dialog.dart';
import '../../shared/markdown_format_toolbar.dart';
import '../../shared/obsidian_markdown_view.dart';
import '../reports/reports_screen.dart';
import '../projects/project_forms.dart';
import '../../core/vault/period_report_data.dart';
import '../../core/vault/training_yaml.dart';
import '../../shared/rich_clipboard.dart';

class NoteScreen extends ConsumerStatefulWidget {
  const NoteScreen({required this.note, this.pickAttachment, super.key});
  final ParsedNote note;
  final Future<FilePickerResult?> Function()? pickAttachment;
  @override
  ConsumerState<NoteScreen> createState() => _NoteScreenState();
}

enum _NoteAction {reading,outline,copyText,copyPath,copyWiki,favorite,trainingYaml,undo,redo,search,properties,attachment,move,delete}

class _NoteScreenState extends ConsumerState<NoteScreen>
    with WidgetsBindingObserver {
  var _editing = false;
  var _readingMode = false;
  var _saving = false;
  bool _pickingAttachment = false;
  bool _changingFavorite = false;
  late ParsedNote _note;
  late final NoteEditingController _editor;
  EncryptedObjectStore? _originStore;
  bool _recoveredUnknownBase = false;
  final _search = TextEditingController();
  final _replacement = TextEditingController();
  final _editorFocus = FocusNode();
  final _searchFocus=FocusNode();
  final _editorFieldKey=GlobalKey();
  var _searching = false;
  bool _searchSensitive=false,_showReplace=false;

  TextEditingController get _source => _editor.text;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _note = widget.note;
    final vault = ref.read(vaultControllerProvider);
    _originStore = vault.ready ? vault.store : null;
    final historyStore=_originStore;
    if(historyStore!=null){
      unawaited(WorkspaceRecentHistory(historyStore).record(_note,
        current:()=>vault.ready&&identical(vault.store,historyStore)).catchError((Object _){}));
    }
    _editor = NoteEditingController(
      path: _note.document.path,
      source: _note.document.text,
      baseHash: _note.document.contentHash,
      store: _originStore,
    )..addListener(_editorChanged);
    unawaited(_loadDraft());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _editor
      ..removeListener(_editorChanged)
      ..dispose();
    _search.dispose();
    _replacement.dispose();
    _editorFocus.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      unawaited(_editor.saveDraft().catchError((Object _) {}));
    }
  }

  @override
  Widget build(BuildContext context){
    final session=ref.watch(sessionControllerProvider),vault=ref.watch(vaultControllerProvider);
    if(session.locked||(_originStore!=null&&(!vault.ready||!identical(vault.store,_originStore)))){
      return const Scaffold(body:Center(child:Text('Хранилище закрыто или переключено')));
    }
    return LayoutBuilder(builder:(context,constraints){
    final compact=constraints.maxWidth<640;
    return Scaffold(
    appBar: AppBar(
      title: Text(_note.title),
      actions: [
        if (!compact && _note.type == VaultEntityType.training && !_editing)
          IconButton(
            tooltip: 'Скопировать YAML тренировки',
            onPressed: _copyTrainingYaml,
            icon: const Icon(Icons.content_copy),
          ),
        if (!compact && _editing) ...[
          IconButton(
            tooltip: 'Отменить',
            onPressed: _editor.canUndo ? _editor.undo : null,
            icon: const Icon(Icons.undo),
          ),
          IconButton(
            tooltip: 'Повторить',
            onPressed: _editor.canRedo ? _editor.redo : null,
            icon: const Icon(Icons.redo),
          ),
          IconButton(
            tooltip: 'Поиск и замена',
            onPressed: _toggleFind,
            icon: const Icon(Icons.find_replace),
          ),
          IconButton(
            tooltip: 'Свойства YAML',
            onPressed: _editProperties,
            icon: const Icon(Icons.tune),
          ),
          IconButton(
            tooltip: 'Вставить вложение',
            onPressed: _saving || _pickingAttachment ? null : _insertAttachment,
            icon: const Icon(Icons.attach_file),
          ),
        ],
        IconButton(
          tooltip:_editing?'Просмотр':'Редактировать',
          onPressed: () => setState(() => _editing = !_editing),
          icon: Icon(_editing ? Icons.visibility : Icons.edit_outlined),
        ),
        if(!compact)...[
          IconButton(
            tooltip: 'Переименовать или переместить',
            onPressed: _saving || _pickingAttachment || _editor.dirty ? null : _moveNote,
            icon: const Icon(Icons.drive_file_move_outline),
          ),
          IconButton(
            tooltip: 'Удалить заметку',
            onPressed: _saving || _pickingAttachment || _editor.dirty ? null : _deleteNote,
            icon: const Icon(Icons.delete_outline),
          ),
        ],
        if (_editing)
          IconButton(
            onPressed: _saving || _pickingAttachment ? null : _save,
            icon: _saving
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2.5),
                  )
                : const Icon(Icons.save_outlined),
          ),
        _noteActions(compact),
      ],
    ),
    body: _editing
        ? Column(
            children: [
              if (_searching) _buildSearchBar(),
              ?_buildSuggestions(),
              MarkdownFormatToolbar(
                enabled: !_saving&&!_pickingAttachment,
                onAction: (action){
                  final next=applyMarkdownEdit(_source.value, action);
                  if(next!=_source.value){
                    _source.value=next;
                  }
                  _editorFocus.requestFocus();
                },
              ),
              Expanded(
                child: CallbackShortcuts(
                  bindings: {
                    const SingleActivator(LogicalKeyboardKey.keyF,control:true):_startFind,
                    const SingleActivator(LogicalKeyboardKey.keyF,meta:true):_startFind,
                    const SingleActivator(LogicalKeyboardKey.f3):()=>_navigateFind(false),
                    const SingleActivator(LogicalKeyboardKey.f3,shift:true):()=>_navigateFind(true),
                    const SingleActivator(
                      LogicalKeyboardKey.keyZ,
                      control: true,
                    ): _editor.undo,
                    const SingleActivator(
                      LogicalKeyboardKey.keyY,
                      control: true,
                    ): _editor.redo,
                    const SingleActivator(LogicalKeyboardKey.keyZ, meta: true):
                        _editor.undo,
                    const SingleActivator(
                      LogicalKeyboardKey.keyZ,
                      meta: true,
                      shift: true,
                    ): _editor.redo,
                  },
                  child: TextField(
                    key:_editorFieldKey,
                    controller: _source,
                    focusNode: _editorFocus,
                    expands: true,
                    maxLines: null,
                    minLines: null,
                    style: const TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 14,
                    ),
                    decoration: const InputDecoration(
                      filled: false,
                      border: InputBorder.none,
                      contentPadding: EdgeInsets.all(20),
                    ),
                    contextMenuBuilder: (context, editableTextState) {
                      final items = editableTextState.contextMenuButtonItems
                          .map(
                            (item) => item.type != ContextMenuButtonType.paste
                                ? item
                                : ContextMenuButtonItem(
                                    type: item.type,
                                    label: item.label,
                                    onPressed: () {
                                      editableTextState.hideToolbar();
                                      RichClipboard.pasteInto(_source);
                                    },
                                  ),
                          )
                          .toList();
                      final selection = _source.selection;
                      if (selection.isValid && !selection.isCollapsed) {
                        final selected = selection.textInside(_source.text).trim();
                        if (selected.isNotEmpty) {
                          items.add(
                            ContextMenuButtonItem(
                              label: 'Создать задачу',
                              onPressed: () {
                                editableTextState.hideToolbar();
                                final projects = ref
                                    .read(vaultControllerProvider)
                                    .index
                                    .projects
                                    .map(
                                      (note) =>
                                          note.frontmatter['project']?.toString() ??
                                          note.title,
                                    )
                                    .toList(growable: false);
                                Navigator.of(context).push(
                                  MaterialPageRoute(
                                    builder: (_) => CreateTaskScreen(
                                      projects: projects,
                                      initialTitle: selected,
                                      source:
                                          '[[${_note.document.path.replaceFirst(RegExp(r'\.md$'), '')}]]',
                                    ),
                                  ),
                                );
                              },
                            ),
                          );
                        }
                      }
                      return AdaptiveTextSelectionToolbar.buttonItems(
                        anchors: editableTextState.contextMenuAnchors,
                        buttonItems: items,
                      );
                    },
                  ),
                ),
              ),
            ],
          )
        : _reportPeriod == null
        ? Column(
            children: [
              if (!_readingMode && _isNative(_note.document.path)) _NativeSummary(note: _note),
              Expanded(
                child: Column(
                  children: [
                    Expanded(
                      child: Align(
                        alignment: Alignment.topCenter,
                        child: ConstrainedBox(
                          key: const ValueKey('note-reading-column'),
                          constraints: BoxConstraints(
                            maxWidth: _readingMode ? 800 : double.infinity,
                          ),
                          child: SizedBox(
                            width: double.infinity,
                            height: double.infinity,
                            child: ObsidianMarkdownView(
                              source: _note.body,
                              notePath: _note.document.path,
                              onWikiLink: _openWikiLink,
                              onToggleTask: _toggleTask,
                            ),
                          ),
                        ),
                      ),
                    ),
                    if (!_readingMode) _Connections(
                      backlinks: ref
                          .read(vaultControllerProvider)
                          .index
                          .backlinks(_note),
                      related: ref
                          .read(vaultControllerProvider)
                          .index
                          .related(_note),
                      onOpen: _openNote,
                    ),
                  ],
                ),
              ),
            ],
          )
        : PeriodReportView(period: _reportPeriod!),
  );
  });
  }

  Widget _noteActions(bool compact){
    final busy=_saving||_pickingAttachment;
    final canDestroy=!busy&&!_editor.dirty;
    PopupMenuItem<_NoteAction> item(_NoteAction action,String label,{bool enabled=true})=>
        PopupMenuItem(value:action,enabled:enabled,child:Text(label));
    return PopupMenuButton<_NoteAction>(tooltip:'Действия заметки',
      onSelected:_runNoteAction,
      itemBuilder:(_)=>[
        if (!_editing && _reportPeriod == null)
          item(_NoteAction.reading, _readingMode ? 'Обычный просмотр' : 'Режим чтения'),
        if(_reportPeriod==null&&markdownOutline(_source.text).isNotEmpty)
          item(_NoteAction.outline,'Оглавление',enabled:!busy),
        if(!_editing&&_reportPeriod==null)item(_NoteAction.search,'Найти в заметке',enabled:!busy),
        item(_NoteAction.copyText,_editor.dirty?'Копировать текущий текст':'Копировать Markdown'),
        item(_NoteAction.copyPath,'Копировать путь'),
        item(_NoteAction.copyWiki,'Копировать Wiki-ссылку',enabled:workspaceWikiLink(_note.document.path)!=null),
        if(workspaceNoteVisible(_note))
          item(_NoteAction.favorite,'Избранное',enabled:!_changingFavorite&&!busy),
        if(compact&&_note.type==VaultEntityType.training&&!_editing)
          item(_NoteAction.trainingYaml,'Скопировать YAML тренировки'),
        if(compact&&_editing)...[
          item(_NoteAction.undo,'Отменить',enabled:_editor.canUndo),
          item(_NoteAction.redo,'Повторить',enabled:_editor.canRedo),
          item(_NoteAction.search,'Поиск и замена'),
          item(_NoteAction.properties,'Свойства YAML'),
          item(_NoteAction.attachment,'Вставить вложение',enabled:!busy),
        ],
        if(compact)...[
          item(_NoteAction.move,'Переименовать или переместить',enabled:canDestroy),
          item(_NoteAction.delete,'Удалить заметку',enabled:canDestroy),
        ],
      ]);
  }

  Future<void> _runNoteAction(_NoteAction action)async{
    switch(action){
      case _NoteAction.reading:
        setState(() => _readingMode = !_readingMode);
        return;
      case _NoteAction.outline: await _openOutline();return;
      case _NoteAction.copyText: await _copyNoteValue(_source.text,'Текст скопирован');return;
      case _NoteAction.copyPath: await _copyNoteValue(_note.document.path,'Путь скопирован');return;
      case _NoteAction.copyWiki:
        final link=workspaceWikiLink(_note.document.path);
        if(link!=null)await _copyNoteValue(link,'Wiki-ссылка скопирована');
        return;
      case _NoteAction.favorite: await _editFavorite();return;
      case _NoteAction.trainingYaml: await _copyTrainingYaml();return;
      case _NoteAction.undo: _editor.undo();return;
      case _NoteAction.redo: _editor.redo();return;
      case _NoteAction.search: _toggleFind();return;
      case _NoteAction.properties: await _editProperties();return;
      case _NoteAction.attachment: await _insertAttachment();return;
      case _NoteAction.move: await _moveNote();return;
      case _NoteAction.delete: await _deleteNote();return;
    }
  }

  Future<void> _openOutline()async{
    if(_saving||_pickingAttachment)return;
    final source=_source.text;
    final headings=markdownOutline(source);
    if(headings.isEmpty)return;
    final vault=ref.read(vaultControllerProvider),session=ref.read(sessionControllerProvider);
    final store=_originStore,profile=session.activeProfileId;
    bool current()=>mounted&&!session.locked&&!session.busy&&session.activeProfileId==profile&&
      (store==null?!vault.ready:vault.ready&&identical(vault.store,store));
    if(!current())return;
    final selected=await showMarkdownOutline(context,headings);
    if(!mounted||selected==null||!current())return;
    if(_source.text!=source){
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(const SnackBar(content:Text('Текст изменился. Откройте оглавление заново.')));
      return;
    }
    setState(()=>_editing=true);
    _source.selection=TextSelection.collapsed(offset:selected.offset);
    WidgetsBinding.instance.addPostFrameCallback((_){
      if(!current()||!_editing||_source.text!=source)return;
      _editorFocus.requestFocus();
      // TextField hosts an EditableText. Ask its public caret-reveal method
      // after the editor has actually been laid out.
      EditableTextState? editor;
      void visit(Element element){
        if(editor!=null)return;
        if(element is StatefulElement&&element.state is EditableTextState){
          editor=element.state as EditableTextState;return;
        }
        element.visitChildren(visit);
      }
      _editorFieldKey.currentContext?.visitChildElements(visit);
      editor?.bringIntoView(TextPosition(offset:selected.offset));
    });
  }

  Future<void> _editFavorite()async{
    if(_changingFavorite||!workspaceNoteVisible(_note))return;
    final session=ref.read(sessionControllerProvider),vault=ref.read(vaultControllerProvider);
    final store=_originStore,profile=session.activeProfileId,path=_note.document.path;
    bool current()=>mounted&&store!=null&&vault.ready&&identical(vault.store,store)&&
      !session.locked&&!session.busy&&session.activeProfileId==profile;
    if(store==null||!current())return;
    setState(()=>_changingFavorite=true);
    try{
      final pins=WorkspacePins.decode(await store.read(workspacePinsKey));
      if(!mounted||!current())return;
      final pinned=pins.paths.contains(path);
      final selected=await showDialog<bool>(
        context:context,
        builder:(context)=>AlertDialog(
          title:const Text('Избранное'),
          content:Text(pinned?'Заметка уже в командном центре.':'Закрепить заметку в командном центре на этом устройстве?'),
          actions:[
            TextButton(onPressed:()=>Navigator.pop(context),child:const Text('Отмена')),
            FilledButton(onPressed:()=>Navigator.pop(context,!pinned),
              child:Text(pinned?'Убрать из избранного':'Добавить в избранное')),
          ],
        ),
      );
      if(selected==null||!current())return;
      final latest=WorkspacePins.decode(await store.read(workspacePinsKey));
      if(!current())return;
      if(latest.paths.contains(path)!=selected){
        final next=latest.toggle(path);
        if(next.paths.contains(path)!=selected)throw StateError('Этот путь нельзя закрепить');
        await store.write(workspacePinsKey,next.encode());
      }
      if(mounted&&current()) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(
          content:Text(selected?'Добавлено в избранное':'Удалено из избранного')));
      }
    }catch(error){
      if(mounted&&current()) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(
          content:Text('Не удалось изменить избранное: $error')));
      }
    }finally{
      if(mounted)setState(()=>_changingFavorite=false);
    }
  }

  Future<void> _copyNoteValue(String value,String message)async{
    try {
      _requireOriginalStore();
      await Clipboard.setData(ClipboardData(text:value));
      if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(message)));
    } catch(_) {
      if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Не удалось скопировать: откройте заметку в текущем хранилище')));
    }
  }

  ReportPeriod? get _reportPeriod =>
      const ReportPeriodResolver().fromNote(_note);

  EncryptedObjectStore _requireOriginalStore() {
    final vault = ref.read(vaultControllerProvider);
    final store = _originStore;
    if (store == null || !vault.ready || !identical(vault.store, store)) {
      throw StateError('Хранилище было переключено');
    }
    return store;
  }

  Future<String> _documentHash(VaultDocument document) async =>
      document.contentHash ?? base64UrlEncode((await Sha256().hash(document.bytes)).bytes);

  void _saveError(Object error) {
    if (!mounted) return;
    final changed = error is NoteRevisionChanged;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(changed
          ? (_editor.dirty ? 'Заметка изменилась после открытия. Черновик остался в редакторе; откройте актуальную версию для сравнения.' : 'Заметка изменилась после открытия. Откройте актуальную версию.')
          : 'Не удалось сохранить: $error'),
      action: changed && _editor.dirty
          ? SnackBarAction(label: 'Копировать', onPressed: () {
              Clipboard.setData(ClipboardData(text: _source.text));
            })
          : null,
    ));
  }

  Future<void> _save() async {
    if (_saving) return;
    setState(() => _saving = true);
    final sync = ref.read(syncControllerProvider);
    final vault = ref.read(vaultControllerProvider);
    final submitted = _source.text;
    try {
      final store = _requireOriginalStore();
      if (_recoveredUnknownBase) throw const NoteRevisionChanged();
      final hash = _editor.baseHash ?? await _documentHash(_note.document);
      if (!mounted) return;
      _requireOriginalStore();
      final savedHash = await sync.saveEditedNote(
        _note.document.path, submitted, expectedHash: hash, expectedStore: store,
      );
      if (!mounted) return;
      await _editor.markSaved(source: submitted, newBaseHash: savedHash);
      if (!mounted) return;
      _requireOriginalStore();
      setState(() {
        _note = vault.index.byPath(_note.document.path) ?? _note;
        _editing = _editor.dirty;
      });
    } catch (error) {
      if (mounted && _editor.dirty) {
        try { await _editor.saveDraft(); } catch (_) {}
      }
      _saveError(error);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _editorChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _loadDraft() async {
    try { await _editor.initialize(); } catch (_) { return; }
    if (!mounted || _editor.recoveredSource == null) return;
    final restore = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Найден автосохранённый черновик'),
        content: Text(_editor.recoveredIsStale
            ? 'С момента создания черновика заметка изменилась. Можно восстановить текст для сравнения, но перезаписать актуальную заметку этим черновиком нельзя.'
            : 'Восстановить изменения, не сохранённые в заметку?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Удалить'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Восстановить'),
          ),
        ],
      ),
    );
    if (!mounted) return;
    try { _requireOriginalStore(); } catch (_) { return; }
    if (restore == true) {
      _editor.recoverDraft();
      _recoveredUnknownBase = _editor.baseHash == null;
      setState(() => _editing = true);
    } else if (restore == false) {
      _editor.discardRecoveredDraft();
    }
  }

  void _startFind(){
    if(_saving||_pickingAttachment)return;
    final session=ref.read(sessionControllerProvider);
    if(session.locked||session.busy)return;
    setState((){_editing=true;_searching=true;});
    WidgetsBinding.instance.addPostFrameCallback((_){
      if(mounted&&_editing&&_searching&&!ref.read(sessionControllerProvider).locked)_searchFocus.requestFocus();
    });
  }

  void _toggleFind(){
    if(_editing&&_searching){
      setState(()=>_searching=false);
      _editorFocus.requestFocus();
    }else{
      _startFind();
    }
  }

  void _navigateFind(bool previous){
    if(!_searching){_startFind();return;}
    if(_saving||_pickingAttachment||ref.read(sessionControllerProvider).locked)return;
    final offset=previous?_editor.findPrevious(_search.text,caseSensitive:_searchSensitive):
        _editor.findNext(_search.text,caseSensitive:_searchSensitive);
    if(offset>=0)_revealFindSelection();
  }

  void _revealFindSelection(){
    final source=_source.text,selection=_source.selection;
    if(!selection.isValid)return;
    final vault=ref.read(vaultControllerProvider),session=ref.read(sessionControllerProvider);
    final store=_originStore,profile=session.activeProfileId;
    bool current()=>mounted&&!session.locked&&!session.busy&&session.activeProfileId==profile&&
        (store==null?!vault.ready:vault.ready&&identical(vault.store,store));
    WidgetsBinding.instance.addPostFrameCallback((_){
      if(!current()||!_editing||_source.text!=source||_source.selection!=selection)return;
      _editorFocus.requestFocus();
      EditableTextState? editor;
      void visit(Element element){
        if(editor!=null)return;
        if(element is StatefulElement&&element.state is EditableTextState){
          editor=element.state as EditableTextState;return;
        }
        element.visitChildren(visit);
      }
      _editorFieldKey.currentContext?.visitChildElements(visit);
      editor?.bringIntoView(TextPosition(offset:selection.extentOffset));
    });
  }

  Widget _buildSearchBar(){
    final count=_editor.searchMatches(_search.text,caseSensitive:_searchSensitive).length;
    final current=_editor.searchCurrentIndex(_search.text,caseSensitive:_searchSensitive);
    final media=MediaQuery.of(context);
    final maxHeight=((media.size.height-media.viewInsets.bottom-100)*.52).clamp(72,260).toDouble();
    Widget control(String tooltip,IconData icon,VoidCallback? onPressed,{bool? selected})=>IconButton(
      tooltip:tooltip,icon:Icon(icon),onPressed:onPressed,isSelected:selected,
      constraints:const BoxConstraints.tightFor(width:36,height:38),padding:EdgeInsets.zero,
    );
    final enabled=!_saving&&!_pickingAttachment;
    return Material(color:Theme.of(context).colorScheme.surfaceContainer,child:ConstrainedBox(
      constraints:BoxConstraints(maxHeight:maxHeight),child:SingleChildScrollView(
        padding:const EdgeInsets.all(8),child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.stretch,children:[
          TextField(controller:_search,focusNode:_searchFocus,enabled:enabled,
            decoration:const InputDecoration(labelText:'Найти',isDense:true,prefixIcon:Icon(Icons.search)),
            onChanged:(_)=>setState((){}),onSubmitted:(_)=>_navigateFind(false)),
          Wrap(spacing:4,runSpacing:2,crossAxisAlignment:WrapCrossAlignment.center,children:[
            Text('$current из $count'),
            control('Предыдущее совпадение',Icons.keyboard_arrow_up,enabled&&count>0?()=>_navigateFind(true):null),
            control('Следующее совпадение',Icons.keyboard_arrow_down,enabled&&count>0?()=>_navigateFind(false):null),
            control('Учитывать регистр',Icons.text_fields,enabled?()=>setState(()=>_searchSensitive=!_searchSensitive):null,selected:_searchSensitive),
            TextButton(onPressed:enabled?()=>setState(()=>_showReplace=!_showReplace):null,child:Text(_showReplace?'Скрыть замену':'Замена')),
            control('Закрыть поиск',Icons.close,_toggleFind),
          ]),
          if(_showReplace)...[
            TextField(controller:_replacement,enabled:enabled,decoration:const InputDecoration(labelText:'Заменить',isDense:true)),
            Wrap(spacing:4,children:[
              TextButton(onPressed:enabled&&current>0?(){
                if(_editor.replaceCurrent(_search.text,_replacement.text,caseSensitive:_searchSensitive))_revealFindSelection();
              }:null,child:const Text('Заменить')),
              TextButton(onPressed:enabled&&count>0?(){
                _editor.replaceAll(_search.text,_replacement.text,caseSensitive:_searchSensitive);
              }:null,child:const Text('Заменить все')),
            ]),
          ],
        ]),
      ),
    ));
  }

  Widget? _buildSuggestions() {
    final vault = ref.read(vaultControllerProvider);
    final wiki = _editor.wikiQuery;
    final tag = _editor.tagQuery;
    Iterable<String> values;
    ValueChanged<String> complete;
    if (wiki != null) {
      values = vault.index.notes
          .where((note) => note.document.path != _note.document.path)
          .where(
            (note) =>
                note.title.toLowerCase().contains(wiki.toLowerCase()) ||
                note.document.path.toLowerCase().contains(wiki.toLowerCase()),
          )
          .map((note) => note.document.path.replaceFirst(RegExp(r'\.md$'), ''));
      complete = _editor.completeWiki;
    } else if (tag != null) {
      values = vault.index.notes
          .expand((note) => note.tags)
          .toSet()
          .where((value) => value.toLowerCase().contains(tag.toLowerCase()));
      complete = _editor.completeTag;
    } else {
      return null;
    }
    final suggestions = values.take(8).toList(growable: false);
    if (suggestions.isEmpty) return null;
    return SizedBox(
      height: 48,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        children: [
          for (final value in suggestions)
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: ActionChip(
                label: Text(value),
                onPressed: () => complete(value),
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _insertAttachment() async {
    if (_saving || _pickingAttachment) return;
    setState(() => _pickingAttachment = true);
    try {
      final store = _requireOriginalStore();
      final folder = ref.read(settingsControllerProvider).attachmentFolder;
      final sync = ref.read(syncControllerProvider);
      if (!AttachmentPolicy.safePath(folder)) throw StateError('Некорректная папка вложений');
      final picked = await (widget.pickAttachment?.call() ?? FilePicker.platform.pickFiles(withData: true));
      if (!mounted || picked == null) return;
      _requireOriginalStore();
      final file = picked.files.singleOrNull;
      final bytes = file?.bytes;
      if (file == null || bytes == null) throw StateError('Не удалось прочитать выбранный файл');
      final name = file.name.replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1f]'), '_').trim();
      if (name.isEmpty || name == '.' || name == '..') throw StateError('Некорректное имя файла');
      String? savedPath;
      for (var suffix = 1; suffix <= 1000; suffix++) {
        if (!mounted) return;
        _requireOriginalStore();
        final filename = suffix == 1 ? name : '${p.basenameWithoutExtension(name)}-$suffix${p.extension(name)}';
        final candidate = p.posix.join(folder, filename);
        try {
          await sync.saveAttachmentIfAbsent(candidate, bytes, expectedStore: store);
          savedPath = candidate;
          break;
        } on VaultPathOccupied {
          // Existing local or remote-only catalogue entry is never overwritten.
        }
      }
      if (!mounted) return;
      _requireOriginalStore();
      if (savedPath == null) throw StateError('Не удалось подобрать свободное имя');
      final image = RegExp(r'\.(png|jpe?g|gif|webp|bmp|svg)$',caseSensitive:false).hasMatch(savedPath);
      _insertText('${image ? '!' : ''}[[$savedPath]]');
    } catch (error) {
      _saveError(error);
    } finally {
      if (mounted) setState(() => _pickingAttachment = false);
    }
  }

  void _insertText(String value) {
    final selection = _source.selection;
    final start = selection.isValid ? selection.start : _source.text.length;
    final end = selection.isValid ? selection.end : start;
    final source = _source.text.replaceRange(start, end, value);
    _editor.replaceValue(
      TextEditingValue(
        text: source,
        selection: TextSelection.collapsed(offset: start + value.length),
      ),
    );
  }

  Future<void> _editProperties() async {
    try {
      _requireOriginalStore();
      final parser = ref.read(vaultControllerProvider).parser;
      final snapshot = _source.text;
      final current = parser.parse(VaultDocument(path:_note.document.path,
        bytes:parser.encode(snapshot),modifiedAt:DateTime.now()));
      final edited = await showDialog<Map<String,String>>(
        context:context,
        builder:(_)=>_YamlPropertiesDialog(values:{
          for(final entry in current.frontmatter.entries)entry.key:_propertyText(entry.value),
        }),
      );
      if(!mounted||edited==null)return;
      _requireOriginalStore();
      if(_source.text!=snapshot)throw const NoteRevisionChanged();
      var source=snapshot;
      for(final entry in edited.entries){
        source=parser.updateFrontmatter(source,[entry.key],
          _propertyValue(entry.value,current.frontmatter[entry.key]));
      }
      _editor.replaceValue(TextEditingValue(text:source));
    }catch(error){
      _saveError(error);
    }
  }

  String _propertyText(Object? value) => value is Map || value is List
      ? jsonEncode(value)
      : value?.toString() ?? '';

  Object? _propertyValue(String value, Object? original) {
    if (original is bool) return value.toLowerCase() == 'true';
    if (original is int) return int.tryParse(value) ?? original;
    if (original is double) return double.tryParse(value) ?? original;
    if (original is Map || original is List) {
      try {
        return jsonDecode(value);
      } catch (_) {
        return original;
      }
    }
    return value;
  }

  Future<void> _toggleTask(int index, bool checked) async {
    if (_saving || _editor.dirty) return;
    setState(() => _saving = true);
    try {
      final store = _requireOriginalStore();
      final sync = ref.read(syncControllerProvider);
      final vault = ref.read(vaultControllerProvider);
      final document = _note.document;
      final hash = await _documentHash(document);
      if (!mounted) return;
      _requireOriginalStore();
      // The renderer supplies the exact marker offset in the visible Markdown
      // body, never an ordinal over frontmatter or fenced examples.
      final body = _note.body;
      final raw = document.text;
      if (index < 1 || index + 1 >= body.length || !raw.endsWith(body) ||
          body[index - 1] != '[' || body[index + 1] != ']' ||
          !const [' ', 'x', 'X'].contains(body[index])) {
        throw StateError('Не удалось однозначно найти задачу. Измените её в текстовом режиме.');
      }
      final absolute = raw.length - body.length + index;
      final source = raw.replaceRange(absolute, absolute + 1, checked ? 'x' : ' ');
      if (source == document.text) return;
      final savedHash = await sync.saveEditedNote(document.path, source,
          expectedHash: hash, expectedStore: store);
      if (!mounted) return;
      _requireOriginalStore();
      final updated = vault.index.byPath(document.path);
      if (updated != null) {
        setState(() {
          _note = updated;
          _editor.replaceValue(TextEditingValue(text: source), recordUndo: true);
        });
        await _editor.markSaved(source: source, newBaseHash: savedHash);
      }
    } catch (error) {
      _saveError(error);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _openWikiLink(String target) {
    void feedback(String message)=>ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(message)));
    late final EncryptedObjectStore store;
    try{store=_requireOriginalStore();}on StateError{
      feedback('Хранилище изменилось. Откройте заметку заново.');return;
    }
    final index=ref.read(vaultControllerProvider).index;
    final found=index.resolveTarget(target,fromPath:_note.document.path);
    if(found.state==VaultLinkState.ignored)return;
    if(found.state==VaultLinkState.ambiguous){feedback('Неоднозначная ссылка. Укажите полный путь.');return;}
    final path=found.path;
    if(path==null){feedback('Ссылка не найдена');return;}
    if(path==_note.document.path)return;
    final note=index.byPath(path);
    if(note!=null){_openNote(note);return;}
    final document=index.documentAt(path);
    if(document==null||!AttachmentPolicy.safePath(path)||path.split('/').any((part)=>part.startsWith('.'))){
      feedback('Файл недоступен');return;
    }
    Navigator.of(context).push(MaterialPageRoute<void>(builder:(_)=>AttachmentInspectorScreen(file:document,expectedStore:store)));
  }

  void _openNote(ParsedNote note) {
    Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (_) => NoteScreen(note: note)));
  }

  Future<void> _moveNote() async {
    if (_saving || _editor.dirty) return;
    try {
      final store = _requireOriginalStore();
      final document = _note.document;
      final path = await showDialog<String>(
        context: context,
        builder: (_) => _MoveNoteDialog(initialPath: document.path),
      );
      if (!mounted || path == null || path == document.path || _editor.dirty) return;
      _requireOriginalStore();
      final hash = await _documentHash(document);
      if (!mounted) return;
      _requireOriginalStore();
      setState(() => _saving = true);
      await ref.read(syncControllerProvider).moveEditedNote(
        document.path, path, expectedHash: hash, expectedStore: store,
      );
      if (!mounted) return;
      _requireOriginalStore();
      final moved = ref.read(vaultControllerProvider).index.byPath(
        path.toLowerCase().endsWith('.md') ? path : '$path.md');
      if (moved != null) {
        Navigator.of(context).pushReplacement(
          MaterialPageRoute<void>(builder: (_) => NoteScreen(note: moved)),
        );
      }
    } catch (error) {
      _saveError(error);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _deleteNote() async {
    if (_saving || _editor.dirty) return;
    try {
      final store = _requireOriginalStore();
      final document = _note.document;
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Удалить заметку?'),
          content: Text('${document.path}\n\nУдаление сохранится локально и будет повторено на WebDAV после восстановления сети.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Отмена')),
            FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Удалить')),
          ],
        ),
      );
      if (!mounted || confirmed != true || _editor.dirty) return;
      _requireOriginalStore();
      final hash = await _documentHash(document);
      if (!mounted) return;
      _requireOriginalStore();
      setState(() => _saving = true);
      await ref.read(syncControllerProvider).deleteEditedNote(document.path, expectedHash: hash, expectedStore: store);
      if (mounted) Navigator.of(context).pop();
    } catch (error) {
      _saveError(error);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _copyTrainingYaml() async {
    await Clipboard.setData(ClipboardData(text: trainingYaml(_note)));
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('YAML тренировки скопирован')));
  }

  bool _isNative(String path) =>
      path.startsWith('Areas/Книги/') ||
      path.startsWith('Areas/Recipes/') ||
      path.startsWith('Areas/Растения/') ||
      path.startsWith('Areas/Чай/') ||
      path.startsWith('Areas/Аптечка/');
}

class _YamlPropertiesDialog extends StatefulWidget {
  const _YamlPropertiesDialog({required this.values});
  final Map<String,String> values;
  @override
  State<_YamlPropertiesDialog> createState()=>_YamlPropertiesDialogState();
}
class _YamlPropertiesDialogState extends State<_YamlPropertiesDialog> {
  late final _controllers={
    for(final entry in widget.values.entries)entry.key:TextEditingController(text:entry.value),
  };
  @override
  void dispose(){
    for(final controller in _controllers.values){controller.dispose();}
    super.dispose();
  }
  @override
  Widget build(BuildContext context)=>AlertDialog(
    title:const Text('Свойства YAML'),
    content:SizedBox(width:620,child:ListView(shrinkWrap:true,children:[
      if(_controllers.isEmpty)const Text('У заметки нет свойств YAML.'),
      for(final entry in _controllers.entries)
        Padding(padding:const EdgeInsets.only(bottom:10),child:TextField(
          controller:entry.value,decoration:InputDecoration(labelText:entry.key))),
    ])),
    actions:[
      TextButton(onPressed:()=>Navigator.pop(context),child:const Text('Отмена')),
      FilledButton(onPressed:()=>Navigator.pop(context,{for(final entry in _controllers.entries)entry.key:entry.value.text}),
        child:const Text('Применить')),
    ],
  );
}

class _MoveNoteDialog extends StatefulWidget {
  const _MoveNoteDialog({required this.initialPath});
  final String initialPath;
  @override
  State<_MoveNoteDialog> createState() => _MoveNoteDialogState();
}

class _MoveNoteDialogState extends State<_MoveNoteDialog> {
  late final _controller = TextEditingController(text: widget.initialPath);
  String? _error;
  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _confirm() {
    final path = _controller.text.trim();
    if (!AttachmentPolicy.safePath(path)) {
      setState(() => _error = 'Укажите относительный путь внутри хранилища');
      return;
    }
    Navigator.pop(context, path);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Переименовать или переместить'),
    content: TextField(controller: _controller, autofocus: true,
      decoration: InputDecoration(labelText: 'Путь внутри vault', errorText: _error)),
    actions: [
      TextButton(onPressed: () => Navigator.pop(context), child: const Text('Отмена')),
      FilledButton(onPressed: _confirm, child: const Text('Переместить')),
    ],
  );
}

class _Connections extends StatelessWidget {
  const _Connections({
    required this.backlinks,
    required this.related,
    required this.onOpen,
  });

  final List<ParsedNote> backlinks;
  final List<ParsedNote> related;
  final ValueChanged<ParsedNote> onOpen;

  @override
  Widget build(BuildContext context) {
    if (backlinks.isEmpty && related.isEmpty) return const SizedBox.shrink();
    return Container(
      width: double.infinity,
      constraints: const BoxConstraints(maxHeight: 132),
      color: Theme.of(context).colorScheme.surfaceContainerLow,
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
      child: ListView(
        children: [
          if (backlinks.isNotEmpty) ...[
            Text(
              'Обратные ссылки',
              style: Theme.of(context).textTheme.labelLarge,
            ),
            Wrap(
              spacing: 6,
              children: [
                for (final note in backlinks)
                  ActionChip(
                    avatar: const Icon(Icons.reply, size: 16),
                    label: Text(note.title),
                    onPressed: () => onOpen(note),
                  ),
              ],
            ),
          ],
          if (related.isNotEmpty) ...[
            Text(
              'Связанные заметки',
              style: Theme.of(context).textTheme.labelLarge,
            ),
            Wrap(
              spacing: 6,
              children: [
                for (final note in related)
                  ActionChip(
                    avatar: const Icon(Icons.hub_outlined, size: 16),
                    label: Text(note.title),
                    onPressed: () => onOpen(note),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _NativeSummary extends StatelessWidget {
  const _NativeSummary({required this.note});
  final ParsedNote note;

  @override
  Widget build(BuildContext context) {
    final fields = note.frontmatter.entries
        .where(
          (entry) =>
              entry.value != null &&
              entry.value.toString().isNotEmpty &&
              !const {
                'tags',
                'title',
                'created',
                'updated',
              }.contains(entry.key),
        )
        .take(8);
    return Container(
      width: double.infinity,
      color: Theme.of(context).colorScheme.surfaceContainerLow,
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
      child: Wrap(
        spacing: 7,
        runSpacing: 7,
        children: fields
            .map(
              (entry) => Chip(
                avatar: const Icon(Icons.label_outline, size: 16),
                label: Text(
                  '${entry.key}: ${_value(entry.value)}',
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            )
            .toList(growable: false),
      ),
    );
  }

  String _value(Object? value) {
    if (value is List) return value.join(', ');
    if (value is Map) return '${value.length} полей';
    return value.toString();
  }
}
