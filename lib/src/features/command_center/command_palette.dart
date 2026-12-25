import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../core/vault/workspace_navigation.dart';

enum WorkspaceCommand {
  note, task, daily, training, collections, lifeLog, analytics, music,
  watch, scan, sync, diagnostics, settings,
}

class WorkspaceSelection {
  const WorkspaceSelection.note(this.notePath) : command = null;
  const WorkspaceSelection.command(this.command) : notePath = null;
  final String? notePath;
  final WorkspaceCommand? command;
}

class _Command {
  const _Command(this.id, this.title, this.subtitle, this.icon);
  final WorkspaceCommand id;
  final String title, subtitle;
  final IconData icon;
}

const _commands = <_Command>[
  _Command(WorkspaceCommand.note, 'Новая заметка', 'Входящие · создать', Icons.note_add_outlined),
  _Command(WorkspaceCommand.task, 'Новая задача', 'Задачи · создать', Icons.add_task),
  _Command(WorkspaceCommand.daily, 'Ежедневник', 'Открыть дневную заметку', Icons.today_outlined),
  _Command(WorkspaceCommand.training, 'Новая тренировка', 'Спорт · записать', Icons.fitness_center),
  _Command(WorkspaceCommand.collections, 'Личные коллекции', 'Растения, пауки, книги, фильмы', Icons.collections_bookmark_outlined),
  _Command(WorkspaceCommand.lifeLog, 'Лог жизни', 'Хронология событий и действий', Icons.timeline),
  _Command(WorkspaceCommand.analytics, 'Аналитика жизни', 'Графики по журналам', Icons.insights_outlined),
  _Command(WorkspaceCommand.music, 'Музыка', 'Музыкальная библиотека', Icons.library_music_outlined),
  _Command(WorkspaceCommand.watch, 'Vellum Watch', 'Часы и импорт здоровья', Icons.watch_outlined),
  _Command(WorkspaceCommand.scan, 'Сканировать QR', 'Открыть карточку по QR-ссылке', Icons.qr_code_scanner),
  _Command(WorkspaceCommand.sync, 'Синхронизация', 'Очередь и конфликты WebDAV', Icons.sync),
  _Command(WorkspaceCommand.diagnostics, 'Диагностика Vault', 'Ссылки, файлы и состояние синхронизации', Icons.health_and_safety_outlined),
  _Command(WorkspaceCommand.settings, 'Настройки', 'Хранилища и параметры', Icons.settings_outlined),
];

Future<WorkspaceSelection?> showCommandPalette(
  BuildContext context, {
  required WorkspaceNavigation navigation,
  required WorkspacePins pins,
  required Future<bool> Function(WorkspacePins) onPinsChanged,
  List<String> recentPaths=const [],
  Future<bool> Function()? onClearRecents,
}) => showDialog<WorkspaceSelection>(
  context: context,
  builder: (context) => _CommandPalette(
    navigation: navigation, pins: pins, onPinsChanged: onPinsChanged,
    recentPaths:recentPaths,onClearRecents:onClearRecents,
  ),
);

class _CommandPalette extends StatefulWidget {
  const _CommandPalette({required this.navigation, required this.pins,
    required this.onPinsChanged,required this.recentPaths,this.onClearRecents});
  final WorkspaceNavigation navigation;
  final WorkspacePins pins;
  final Future<bool> Function(WorkspacePins) onPinsChanged;
  final List<String> recentPaths;
  final Future<bool> Function()? onClearRecents;

  @override
  State<_CommandPalette> createState() => _CommandPaletteState();
}

class _CommandPaletteState extends State<_CommandPalette> {
  final _query = TextEditingController();
  late final _focus=FocusNode(onKeyEvent:_handleKey);
  final _list=ScrollController();
  final _selectedKey=GlobalKey();
  int _selected=0;
  bool _submitted=false;
  Timer? _debounce;
  late WorkspacePins _pins = widget.pins;
  late List<String> _recentPaths=List.of(widget.recentPaths.toSet());
  String _value = '';
  String? _error;
  bool _saving = false;

  @override
  void dispose() {
    _debounce?.cancel();
    _query.dispose();
    _focus.dispose();
    _list.dispose();
    super.dispose();
  }

  List<_Command> get _matchedCommands {
    final terms = _value.trim().toLowerCase().split(RegExp(r'\s+'))
      .where((part) => part.isNotEmpty).toList();
    return _commands.where((c) => terms.every((t) =>
      '${c.title} ${c.subtitle}'.toLowerCase().contains(t))).toList();
  }

  void _changed(String value) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 110), () {
      if (mounted) setState(() {_value=value;_selected=0;});
    });
  }

  List<WorkspaceHit> get _favoriteHits=>[
    for(final path in _pins.paths)if(widget.navigation.noteAt(path)!=null)
      WorkspaceHit(widget.navigation.noteAt(path)!,0,''),
  ];
  List<WorkspaceHit> get _recentHits=>[
    for(final path in _recentPaths)
      if(!_pins.paths.contains(path)&&widget.navigation.noteAt(path)!=null)
        WorkspaceHit(widget.navigation.noteAt(path)!,0,''),
  ];
  List<WorkspaceHit> get _hits=>_value.trim().isEmpty
      ? [..._favoriteHits,..._recentHits]
      : widget.navigation.search(_value);

  void _flushQuery(String value){
    _debounce?.cancel();
    if(_value!=value){_value=value;_selected=0;}
  }

  KeyEventResult _handleKey(FocusNode node,KeyEvent event){
    if(event is! KeyDownEvent&&event is! KeyRepeatEvent)return KeyEventResult.ignored;
    final keyboard=HardwareKeyboard.instance;
    if(keyboard.isControlPressed||keyboard.isAltPressed||keyboard.isMetaPressed||keyboard.isShiftPressed||
        (_query.value.composing.isValid&&!_query.value.composing.isCollapsed)){return KeyEventResult.ignored;}
    if(event.logicalKey==LogicalKeyboardKey.arrowDown||event.logicalKey==LogicalKeyboardKey.arrowUp){
      _flushQuery(_query.text);
      final count=_hits.length+_matchedCommands.length;
      if(count>0){
        setState(()=>_selected=(_selected+(event.logicalKey==LogicalKeyboardKey.arrowDown?1:-1)).clamp(0,count-1).toInt());
        WidgetsBinding.instance.addPostFrameCallback((_){
          if(!mounted)return;
          final target=_selectedKey.currentContext;
          if(target!=null){
            Scrollable.ensureVisible(target,duration:const Duration(milliseconds:100),alignmentPolicy:ScrollPositionAlignmentPolicy.keepVisibleAtEnd);
          }else if(_list.hasClients&&_list.position.hasContentDimensions){
            final offset=(_selected*80.0-_list.position.viewportDimension/2).clamp(0.0,_list.position.maxScrollExtent).toDouble();
            _list.animateTo(offset,duration:const Duration(milliseconds:100),curve:Curves.easeOut);
          }
        });
      }
      return KeyEventResult.handled;
    }
    if(event is KeyDownEvent&&(event.logicalKey==LogicalKeyboardKey.enter||event.logicalKey==LogicalKeyboardKey.numpadEnter)){
      _submit(_query.text);return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  void _submit(String text){
    if(_submitted)return;
    _flushQuery(text);
    final hits=_hits,commands=_matchedCommands,count=hits.length+commands.length;
    if(count==0){setState((){});return;}
    final index=_selected.clamp(0,count-1).toInt();
    _submitted=true;
    Navigator.pop(context,index<hits.length
      ?WorkspaceSelection.note(hits[index].note.document.path)
      :WorkspaceSelection.command(commands[index-hits.length].id));
  }

  Future<void> _togglePin(String path) async {
    if (_saving) return;
    final next = _pins.toggle(path);
    setState(() { _saving = true; _error = null; });
    var ok = false;
    try {
      ok = await widget.onPinsChanged(next);
    } catch (_) {
      ok = false;
    }
    if (!mounted) return;
    setState(() {
      if (ok) { _pins = next; } else { _error = 'Не удалось сохранить избранное'; }
      _saving = false;
    });
  }

  Future<void> _clearRecents()async{
    final clear=widget.onClearRecents;
    if(_saving||clear==null)return;
    setState((){_saving=true;_error=null;});
    var ok=false;
    try{ok=await clear();}catch(_){}
    if(!mounted)return;
    setState((){
      _saving=false;
      if(ok){_recentPaths=[];_selected=0;}else{_error='Не удалось очистить историю открытий';}
    });
  }

  Widget _noteRow(WorkspaceHit hit,bool selected) {
    final note = hit.note, path = hit.note.document.path;
    final pinned = _pins.paths.contains(path);
    return ListTile(
      key:selected?_selectedKey:ValueKey(path),
      selected:selected,
      leading: Icon(pinned ? Icons.push_pin_outlined : _value.trim().isEmpty?Icons.history:Icons.description_outlined),
      title: Text(note.title, maxLines: 2, overflow: TextOverflow.ellipsis),
      subtitle: Text(hit.context.isEmpty ? path : '$path\n${hit.context}',
          maxLines: 2, overflow: TextOverflow.ellipsis),
      trailing: IconButton(
        tooltip: pinned ? 'Убрать из избранного' : 'В избранное',
        icon: Icon(pinned ? Icons.star : Icons.star_border),
        onPressed: _saving ? null : () => _togglePin(path),
      ),
      onTap: () => Navigator.pop(context, WorkspaceSelection.note(path)),
    );
  }

  Widget _heading(String text) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 12, 12, 2),
    child: Text(text, style: Theme.of(context).textTheme.labelLarge),
  );

  @override
  Widget build(BuildContext context) {
    final narrow = MediaQuery.sizeOf(context).width < 440;
    final hits=_hits,commands=_matchedCommands,count=hits.length+commands.length;
    _selected=count==0?0:_selected.clamp(0,count-1).toInt();
    final emptyQuery=_value.trim().isEmpty;
    final favoriteCount=emptyQuery?_favoriteHits.length:0;
    final rows = <Widget>[
      if(emptyQuery)...[
        if(favoriteCount>0)_heading('Избранное'),
        for(var i=0;i<favoriteCount;i++)_noteRow(hits[i],i==_selected),
        if(_recentPaths.isNotEmpty)Row(children:[
          Expanded(child:_heading('Недавно открыты')),
          if(widget.onClearRecents!=null)IconButton(
            tooltip:'Очистить историю открытий',icon:const Icon(Icons.clear_all),
            onPressed:_saving?null:()=>_clearRecents()),
        ]),
        for(var i=favoriteCount;i<hits.length;i++)_noteRow(hits[i],i==_selected),
      ]else...[
        if(hits.isNotEmpty)_heading('Заметки'),
        for(var i=0;i<hits.length;i++)_noteRow(hits[i],i==_selected),
      ],
      if (commands.isNotEmpty) _heading('Команды'),
      for(var i=0;i<commands.length;i++)
        ListTile(
          key:hits.length+i==_selected?_selectedKey:ValueKey(commands[i].id),
          selected:hits.length+i==_selected,
          leading: Icon(commands[i].icon),
          title: Text(commands[i].title,maxLines:2,overflow:TextOverflow.ellipsis),
          subtitle:Text(commands[i].subtitle,maxLines:2,overflow:TextOverflow.ellipsis),
          onTap:()=>Navigator.pop(context,WorkspaceSelection.command(commands[i].id)), 
        ),
      if (hits.isEmpty && commands.isEmpty)
        const Padding(padding: EdgeInsets.all(24),
          child: Center(child: Text('Ничего не найдено'))),
    ];
    return Dialog(
      insetPadding: EdgeInsets.symmetric(horizontal: narrow ? 8 : 32, vertical: 16),
      child: SizedBox(
        width: 680, height: 620,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 8, 4),
              child: Row(children: [
                Expanded(child: Text('Командный центр',
                  style: Theme.of(context).textTheme.titleLarge,
                  maxLines: 2)),
                IconButton(tooltip: 'Закрыть', icon: const Icon(Icons.close),
                  onPressed: () => Navigator.pop(context)),
              ]),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
              child: TextField(
                controller: _query,
                focusNode:_focus,
                autofocus: !narrow,
                textInputAction: TextInputAction.search,
                onChanged: _changed,
                onSubmitted: _submit,
                decoration: const InputDecoration(
                  prefixIcon: Icon(Icons.search),
                  hintText: 'Заметка или команда',
                  border: OutlineInputBorder(),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: Text('Локальный поиск · #тег · path:папка',
                maxLines: 2,
                style: Theme.of(context).textTheme.bodySmall),
            ),
            if (_error != null)
              Padding(padding: const EdgeInsets.all(8), child: Text(_error!)),
            const Divider(height: 12),
            Expanded(child: ListView.builder(controller:_list,itemCount: rows.length,
              itemBuilder: (_, index) => rows[index])),
          ],
        ),
      ),
    );
  }
}
