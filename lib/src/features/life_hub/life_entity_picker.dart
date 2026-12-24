import 'package:flutter/material.dart';
import '../../core/vault/life_hub.dart';
import '../../core/vault/vault_models.dart';

String _normalized(String value) =>
    value.toLowerCase().replaceAll('ё', 'е').trim();
String _identity(ParsedNote note) => [
  lifeText(note.frontmatter['id']), lifeText(note.frontmatter['species']),
].where((value) => value.trim().isNotEmpty).join(' · ');

List<ParsedNote> filterLifeEntities(Iterable<ParsedNote> notes, String query) {
  final terms = _normalized(query).split(RegExp(r'\s+')).where((s)=>s.isNotEmpty);
  final result = notes.where((note) {
    final text = _normalized([
      lifeTitle(note), note.title, note.document.path, _identity(note),
      ...note.aliases, ...note.tags,
    ].join(' '));
    return terms.every(text.contains);
  }).toList()
    ..sort((a,b) {
      final order = _normalized(lifeTitle(a)).compareTo(_normalized(lifeTitle(b)));
      return order != 0 ? order : a.document.path.compareTo(b.document.path);
    });
  return result;
}

Future<ParsedNote?> showLifeEntityPicker(BuildContext context,
    {required String title, required List<ParsedNote> notes}) =>
  showModalBottomSheet<ParsedNote>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (_) => _LifeEntityPicker(title:title,notes:List.unmodifiable(notes)),
  );

class _LifeEntityPicker extends StatefulWidget {
  const _LifeEntityPicker({required this.title,required this.notes});
  final String title;
  final List<ParsedNote> notes;
  @override
  State<_LifeEntityPicker> createState()=>_LifeEntityPickerState();
}

class _LifeEntityPickerState extends State<_LifeEntityPicker> {
  final _query=TextEditingController();
  String _text='';
  @override
  void dispose(){
    _query.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme=Theme.of(context);
    final matches=filterLifeEntities(widget.notes,_text);
    return Padding(
      padding: EdgeInsets.only(bottom:MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        top:false,
        child: LayoutBuilder(builder:(context,constraints)=>SizedBox(
          height:constraints.maxHeight*.86,
          child:Column(
            children:[
              Padding(
                padding:const EdgeInsets.fromLTRB(16,0,16,6),
                child:Row(children:[
                  Expanded(child:Text(widget.title,style:theme.textTheme.titleLarge,
                    maxLines:1,overflow:TextOverflow.ellipsis)),
                  Text('${matches.length}/${widget.notes.length}',
                    style:theme.textTheme.labelMedium),
                ]),
              ),
              Padding(
                padding:const EdgeInsets.symmetric(horizontal:12,vertical:6),
                child:TextField(
                  controller:_query,
                  onChanged:(value)=>setState(()=>_text=value),
                  decoration:InputDecoration(
                    prefixIcon:const Icon(Icons.search),
                    hintText:'Имя, вид или ID',
                    suffixIcon:_text.isEmpty?null:IconButton(
                      tooltip:'Очистить поиск',icon:const Icon(Icons.clear),
                      onPressed:(){_query.clear();setState(()=>_text='');},
                    ),
                  ),
                ),
              ),
              Expanded(child:matches.isEmpty
                ? const Center(child:Text('Карточки не найдены'))
                : ListView.separated(
                    keyboardDismissBehavior:ScrollViewKeyboardDismissBehavior.onDrag,
                    itemCount:matches.length,
                    separatorBuilder:(_,_)=>const Divider(height:1,indent:16,endIndent:16),
                    itemBuilder:(context,index){
                      final note=matches[index],identity=_identity(note);
                      return ListTile(
                        key:ValueKey(note.document.path),
                        leading:const Icon(Icons.bookmark_border),
                        title:Text(lifeTitle(note),maxLines:2,
                          overflow:TextOverflow.ellipsis),
                        subtitle:Text(identity.isEmpty?note.document.path:
                          '$identity\n${note.document.path}',
                          maxLines:2,overflow:TextOverflow.ellipsis),
                        trailing:const Icon(Icons.chevron_right),
                        onTap:()=>Navigator.pop(context,note),
                      );
                    },
                  )),
            ],
          ),
        )),
      ),
    );
  }
}
