import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/vault/care_batch_service.dart';
import '../../core/vault/life_hub.dart';
import '../../core/vault/vault_models.dart';

class CareBatchDraft {
  const CareBatchDraft({required this.targets, required this.action, required this.at,
    required this.result, required this.comment});
  final List<CareTarget> targets;
  final String action;
  final DateTime at;
  final String result, comment;
}

Future<void> showBatchCare(BuildContext context, WidgetRef ref, List<ParsedNote> notes) async {
  final vault = ref.read(vaultControllerProvider);
  final session = ref.read(sessionControllerProvider);
  final sync = ref.read(syncControllerProvider);
  if (!vault.ready || session.locked || session.busy) return;
  final store = vault.store;
  final profile = session.activeProfileId;
  bool current() => context.mounted && vault.ready && identical(vault.store, store) &&
      !session.locked && !session.busy && session.activeProfileId == profile;
  final section = lifeSections.firstWhere((s) => s.key == 'arachnids');
  final counts = <String, int>{};
  for (final note in notes.where(section.includes)) {
    final id = lifeText(note.frontmatter['id']);
    counts.update(id, (n) => n + 1, ifAbsent: () => 1);
  }
  final candidates = notes.where((note) {
    final id = lifeText(note.frontmatter['id']);
    return section.includes(note) && id.isNotEmpty && counts[id] == 1;
  }).toList();
  if (candidates.isEmpty) {
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Нет однозначно идентифицированных особей')));
    return;
  }
  final count = await showDialog<int>(
    context: context, barrierDismissible: false,
    builder: (_) => CareBatchEditor(notes: candidates, save: (draft) {
      if (!current()) throw StateError('Хранилище было переключено. Запись отменена.');
      return CareBatchService(vault, sync).record(targets: draft.targets,
        action: draft.action, at: draft.at, expectedStore: store,
        result: draft.result, comment: draft.comment);
    }),
  );
  if (count != null && context.mounted && current()) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Записано локально: $count особей')));
  }
}

class CareBatchEditor extends StatefulWidget {
  const CareBatchEditor({required this.notes, required this.save, super.key});
  final List<ParsedNote> notes;
  final Future<int> Function(CareBatchDraft) save;
  @override
  State<CareBatchEditor> createState() => _CareBatchEditorState();
}

class _CareBatchEditorState extends State<CareBatchEditor> {
  final _selected = <String>{};
  final _result = TextEditingController(), _comment = TextEditingController();
  String? _action, _error;
  bool _saving = false;
  DateTime _date = DateTime.now();
  @override
  void dispose() {
    _result.dispose();
    _comment.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final day = await showDatePicker(context: context, firstDate: DateTime(2000),
      lastDate: DateTime.now(), initialDate: _date);
    if (mounted && day != null) {
      setState(() => _date = DateTime(day.year,day.month,day.day,_date.hour,_date.minute));
    }
  }

  Future<void> _submit() async {
    if (_saving || _action == null || _selected.isEmpty) return;
    final targets = [
      for (final note in widget.notes)
        if (_selected.contains(note.document.path))
          (path: note.document.path, id: lifeText(note.frontmatter['id'])),
    ];
    setState(() { _saving = true; _error = null; });
    try {
      final count = await widget.save(CareBatchDraft(targets:targets,action:_action!,at:_date,
        result:_result.text,comment:_comment.text));
      if (mounted) { setState(() => _saving=false); Navigator.pop(context,count); }
    } catch (error) {
      if(mounted)setState((){_saving=false;_error=error.toString();});
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(canPop: !_saving, child: AlertDialog(
    title: const Text('Групповой уход'),
    content: SizedBox(
      width: 440,
      child: SingleChildScrollView(child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text('Выберите только особей, за которыми действительно выполнили это действие.'),
          const SizedBox(height: 8),
          Text('Выбрано: ${_selected.length} из ${widget.notes.length}',
            style: Theme.of(context).textTheme.titleSmall),
          for (final note in widget.notes)
            CheckboxListTile(
              key: ValueKey(note.document.path),
              title: Text(lifeText(note.frontmatter['id'])),
              subtitle: Text(lifeText(note.frontmatter['species']).isEmpty ? lifeTitle(note) : lifeText(note.frontmatter['species'])),
              contentPadding: EdgeInsets.zero,
              dense: true,
              controlAffinity: ListTileControlAffinity.leading,
              value: _selected.contains(note.document.path),
              onChanged: _saving ? null : (value) => setState(() {
                if (value == true) {
                  _selected.add(note.document.path);
                } else {
                  _selected.remove(note.document.path);
                }
              }),
            ),
          const SizedBox(height: 8),
          DropdownButtonFormField<String>(
            isExpanded: true,
            initialValue: _action,
            decoration: const InputDecoration(labelText: 'Действие'),
            items: [for (final action in careActions) DropdownMenuItem(value: action, child: Text(action, overflow: TextOverflow.ellipsis))],
            onChanged: _saving ? null : (value) => setState(() => _action = value),
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(onPressed: _saving ? null : _pickDate, icon: const Icon(Icons.calendar_today), label: Text(lifeDay(_date))),
          TextField(controller: _result, enabled: !_saving, decoration: const InputDecoration(labelText: 'Результат / корм / способ')),
          const SizedBox(height: 6),
          TextField(controller: _comment, enabled: !_saving, maxLines: 2, decoration: const InputDecoration(labelText: 'Общий комментарий')),
          if (_error != null) Text(_error!,style:TextStyle(color:Theme.of(context).colorScheme.error)),
        ],
      )),
    ),
    actions: [
      TextButton(onPressed: _saving ? null : () => Navigator.pop(context), child: const Text('Отмена')),
      FilledButton(
        onPressed: _saving || _action == null || _selected.isEmpty ? null : _submit,
        child: Text(_saving ? 'Сохранение…' : 'Записать уход'),
      ),
    ],
  ));
}

class CollectionActionDetails {
  const CollectionActionDetails({required this.at,required this.result,required this.comment});
  final DateTime at;
  final String result,comment;
}

class CollectionActionEditor extends StatefulWidget {
  const CollectionActionEditor({required this.title,required this.action,required this.showResult,required this.save,super.key});
  final Future<void> Function(CollectionActionDetails) save;
  final String title,action;
  final bool showResult;
  @override
  State<CollectionActionEditor> createState()=>_CollectionActionEditorState();
}

class _CollectionActionEditorState extends State<CollectionActionEditor> {
  final _memo=TextEditingController(),_result=TextEditingController();
  DateTime _date=DateTime.now();
  bool _saving=false;
  String? _error;
  @override
  void dispose(){
    _memo.dispose();_result.dispose();super.dispose();
  }
  Future<void> _pickDate() async {
    final day=await showDatePicker(context:context,firstDate:DateTime(2000),lastDate:DateTime.now(),initialDate:_date);
    if(mounted&&day!=null){
      setState(()=>_date=DateTime(day.year,day.month,day.day,_date.hour,_date.minute));
    }
  }
  Future<void> _submit() async {
    if(_saving)return;
    setState((){_saving=true;_error=null;});
    try{
      await widget.save(CollectionActionDetails(at:_date,result:_result.text,comment:_memo.text));
      if(mounted){setState(()=>_saving=false);Navigator.pop(context,true);}
    }catch(error){if(mounted)setState((){_saving=false;_error=error.toString();});}
  }
  @override
  Widget build(BuildContext context)=>PopScope(canPop:!_saving,child:AlertDialog(
    title:Text(widget.action),
    content:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[
      Text(widget.title),
      const SizedBox(height:12),
      OutlinedButton.icon(onPressed:_saving?null:_pickDate,icon:const Icon(Icons.calendar_today),label:Text(lifeDay(_date))),
      if(widget.showResult)TextField(controller:_result,enabled:!_saving,decoration:const InputDecoration(labelText:'Результат / корм / способ')),
      const SizedBox(height:8),
      TextField(controller:_memo,enabled:!_saving,maxLines:3,decoration:const InputDecoration(labelText:'Комментарий')),
      if(_error!=null)Text(_error!,style:TextStyle(color:Theme.of(context).colorScheme.error)),
    ])),
    actions:[
      TextButton(onPressed:_saving?null:()=>Navigator.pop(context),child:const Text('Отмена')),
      FilledButton(onPressed:_saving?null:_submit,child:Text(_saving?'Сохранение…':'Записать')),
    ],
  ));
}
