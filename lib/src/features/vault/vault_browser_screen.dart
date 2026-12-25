import '../life_hub/collections_hub_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/crypto/encrypted_object_store.dart';
import '../../core/vault/native_entity.dart';
import '../../core/sync/attachment_policy.dart';
import '../../core/vault/vault_models.dart';
import '../../core/vault/vault_tags.dart';
import '../../shared/entity_form_sheet.dart';
import '../../shared/page_scaffold.dart';
import '../../shared/cached_vault_image.dart';
import 'note_screen.dart';
import 'attachment_batch_pin_dialog.dart';
import 'attachment_inspector_screen.dart';

class VaultBrowserScreen extends ConsumerStatefulWidget {
  const VaultBrowserScreen({super.key});
  @override
  ConsumerState<VaultBrowserScreen> createState() => _VaultBrowserScreenState();
}

class _VaultBrowserScreenState extends ConsumerState<VaultBrowserScreen> {
  var _query = '';
  var _folder = '';
  VaultTagFilter? _tag;
  Object? _folderStore;
  String? _folderProfile;
  var _category = 'Все';
  var _sort = _VaultSort.modifiedDesc;
  static const _categories = [
    'Все',
    'Книги',
    'Рецепты',
    'Растения',
    'Чай',
    'Аптечка',
    'Заметки',
    'Файлы',
    'В облаке',
    'Файлы офлайн',
  ];

  @override
  Widget build(BuildContext context) {
    final controller = ref.watch(vaultControllerProvider);
    final sync=ref.watch(syncControllerProvider);
    final session=ref.watch(sessionControllerProvider);
    if(session.locked)return const SizedBox.shrink();
    final store=controller.ready?controller.store:null;
    final profile=sync.activeProfile?.id;
    if(!identical(store,_folderStore)||profile!=_folderProfile){
      _folderStore=store;
      _folderProfile=profile;
      _folder='';
      _tag=null;
      _query='';
      _category='Все';
    }
    final searched = controller.index.search(_query);
    final scope = searched.where((note)=>_withinFolder(note.document.path)&&_matchesCategory(note));
    final notes = scope.where((note)=>_tag?.matches(note)??true).toList()
      ..sort(_compareNotes);
    final files =
        (_tag==null && const ['Все', 'Файлы', 'В облаке', 'Файлы офлайн'].contains(_category)
              ? controller.index
                    .searchFiles(_query)
                    .where((file)=>_withinFolder(file.path))
                    .where(
                      (file) => _category == 'В облаке'
                          ? file.remoteOnly
                          : _category == 'Файлы офлайн'
                          ? !file.remoteOnly
                          : true,
                    )
                    .toList()
              : <VaultDocument>[])
          ..sort(_compareFiles);
    final narrow = MediaQuery.sizeOf(context).width < 380;
    return PageScaffold(
      title: 'Коллекции',
      subtitle: 'Книги, рецепты, растения и остальные данные',
      actions: [
        if(sync.activeProfile!=null&&files.any((file)=>AttachmentPolicy.isAttachment(file.path)))
          IconButton.filledTonal(tooltip:'Закрепить выбранные вложения',icon:const Icon(Icons.offline_pin_outlined),
            onPressed:sync.busy?null:()=>_pinVisibleFiles(files)),
        IconButton.filledTonal(
          tooltip: 'Интерактивные разделы',
          onPressed: () => Navigator.of(context).push(
            MaterialPageRoute(builder: (_) => const CollectionsHubScreen()),
          ),
          icon: const Icon(Icons.dashboard_customize_outlined),
        ),
        IconButton.filled(
          tooltip: 'Добавить',
          onPressed: () => showCreateEntityPicker(context, ref),
          icon: const Icon(Icons.add),
        ),
      ],
      child: CustomScrollView(
        slivers: [
          SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                narrow ? 12 : 20,
                0,
                narrow ? 12 : 20,
                10,
              ),
              child: SearchBar(
                key: ValueKey((_folderStore,_folderProfile)),
                hintText: narrow ? 'Поиск' : 'Поиск по коллекциям',
                leading: const Icon(Icons.search),
                onChanged: (value) => setState(() => _query = value),
              ),
            ),
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: narrow ? 12 : 20),
              child: _VaultFilterBar(
                categories: _categories,
                category: _category,
                sort: _sort,
                onCategory: (value) => setState(() {
                  _category=value;
                  if(const ['Файлы','В облаке','Файлы офлайн'].contains(value))_tag=null;
                }),
                onSort: (value) => setState(() => _sort = value),
              ),
            ),
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.fromLTRB(narrow?12:20,6,narrow?12:20,0),
              child: Tooltip(message:'Папка',child:OutlinedButton(
                onPressed: _chooseFolder,
                child: Row(children:[
                  const Icon(Icons.folder_open_outlined,size:20),
                  const SizedBox(width:8),
                  Expanded(child:Text(_folder.isEmpty?'Все папки':_folder,maxLines:1,overflow:TextOverflow.ellipsis)),
                  const Icon(Icons.arrow_drop_down),
                ]),
              )),
            ),
          ),
          if(!const ['Файлы','В облаке','Файлы офлайн'].contains(_category))
            SliverToBoxAdapter(child:Padding(
              padding:EdgeInsets.fromLTRB(narrow?12:20,6,narrow?12:20,0),
              child:Row(children:[
                Expanded(child:Tooltip(message:'Теги',child:OutlinedButton(
                  onPressed:_chooseTag,
                  child:Row(children:[
                    const Icon(Icons.tag,size:20),
                    const SizedBox(width:8),
                    Expanded(child:Text(_tag==null?'Все теги':'#${_tag!.tag}${_tag!.includeNested?' + вложенные':''}',
                      maxLines:1,overflow:TextOverflow.ellipsis)),
                    const Icon(Icons.arrow_drop_down),
                  ]),
                ))),
                if(_tag!=null)IconButton(tooltip:'Очистить тег',icon:const Icon(Icons.close),
                  onPressed:()=>setState(()=>_tag=null)),
              ]),
            )),
          const SliverToBoxAdapter(child: SizedBox(height: 12)),
          if (notes.isEmpty && files.isEmpty)
            const SliverFillRemaining(
              hasScrollBody: false,
              child: Center(child: Text('В этой коллекции пока ничего нет')),
            )
          else
            SliverPadding(
              padding: EdgeInsets.fromLTRB(
                narrow ? 8 : 16,
                0,
                narrow ? 8 : 16,
                28,
              ),
              sliver: SliverGrid(
                gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
                  maxCrossAxisExtent: narrow ? 500 : 390,
                  mainAxisExtent: narrow ? 154 : 174,
                  crossAxisSpacing: 10,
                  mainAxisSpacing: 10,
                ),
                delegate: SliverChildBuilderDelegate(
                  childCount: notes.length + files.length,
                  (context, index) => index < notes.length
                      ? _EntityCard(
                          note: notes[index],
                          onTap: () => _open(notes[index]),
                        )
                      : _FileCard(file: files[index - notes.length]),
                ),
              ),
            ),
        ],
      ),
    );
  }

  bool _withinFolder(String path)=>_folder.isEmpty||path.startsWith('$_folder/');

  Future<void> _chooseTag()async{
    final vault=ref.read(vaultControllerProvider),sync=ref.read(syncControllerProvider);
    final session=ref.read(sessionControllerProvider);
    if(session.locked)return;
    final store=vault.ready?vault.store:null,profile=sync.activeProfile?.id;
    final facets=VaultTagFilter.facets(vault.index.search(_query)
      .where((note)=>_withinFolder(note.document.path)&&_matchesCategory(note)));
    final selected=await showDialog<VaultTagFilter>(context:context,
      builder:(_)=>_VaultPickerGuard(store:store,profile:profile,
        child:_VaultTagPicker(facets:facets,selected:_tag)));
    if(!mounted||selected==null||session.locked||!identical(vault.ready?vault.store:null,store)||sync.activeProfile?.id!=profile)return;
    setState(()=>_tag=selected);
  }

  Future<void> _chooseFolder()async{
    final vault=ref.read(vaultControllerProvider),sync=ref.read(syncControllerProvider);
    final session=ref.read(sessionControllerProvider);
    if(session.locked)return;
    final store=vault.ready?vault.store:null,profile=sync.activeProfile?.id;
    final folders=<String,int>{};
    for(final path in {
      ...vault.index.notes.map((note)=>note.document.path),
      ...vault.index.searchFiles('').map((file)=>file.path),
    }){
      if(path.startsWith('.pavel-vault/'))continue;
      var end=path.indexOf('/');
      while(end>0){
        folders.update(path.substring(0,end),(count)=>count+1,ifAbsent:()=>1);
        end=path.indexOf('/',end+1);
      }
    }
    final ordered=folders.keys.toList()..sort((a,b)=>a.toLowerCase().compareTo(b.toLowerCase()));
    final selected=await showDialog<String>(context:context,
      builder:(_)=>_VaultPickerGuard(store:store,profile:profile,child:_VaultFolderPicker(folders:ordered,counts:folders,selected:_folder)));
    if(!mounted||selected==null||session.locked||!identical(vault.ready?vault.store:null,store)||sync.activeProfile?.id!=profile)return;
    setState(()=>_folder=selected);
  }

  Future<void> _pinVisibleFiles(List<VaultDocument> files)async{
    final vault=ref.read(vaultControllerProvider),sync=ref.read(syncControllerProvider);
    final session=ref.read(sessionControllerProvider);
    if(!vault.ready||session.locked||session.busy||sync.busy||sync.activeProfile==null)return;
    final store=vault.store,profile=sync.activeProfile!.id;
    bool current()=>mounted&&vault.ready&&identical(vault.store,store)&&!session.locked&&!session.busy&&!sync.busy&&sync.activeProfile?.id==profile;
    final visible=files.where((file)=>AttachmentPolicy.isAttachment(file.path)).map((file)=>file.path).toSet();
    try {
      final catalogue=await vault.cache.listMetadata();
      if(!mounted||!current())return;
      final choices=catalogue.where((item)=>visible.contains(item.path)).toList()..sort((a,b)=>a.path.compareTo(b.path));
      if(choices.isEmpty)throw StateError('Нет подходящих вложений');
      final selected=await showDialog<Set<String>>(context:context,builder:(_)=>AttachmentBatchPinDialog(catalogue:choices));
      if(selected==null||selected.isEmpty||!mounted)return;
      if(!current())throw StateError('Хранилище изменилось. Откройте подборку заново');
      final latest=(await vault.cache.listMetadata()).map((item)=>item.path).toSet();
      if(!current()||!latest.containsAll(selected))throw StateError('Список файлов изменился. Откройте подборку заново');
      await sync.setAttachmentsPinned(selected,true,expectedStore:store);
      if(mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('Закреплено: ${selected.length}. Облачные файлы загрузятся при следующей синхронизации.')));
    } catch(error) {
      if(mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('Не удалось закрепить вложения: $error')));
    }
  }

  bool _matchesCategory(ParsedNote note) => switch (_category) {
    'Книги' => note.document.path.startsWith('Areas/Книги/'),
    'Рецепты' => note.document.path.startsWith('Areas/Recipes/'),
    'Растения' => note.document.path.startsWith('Areas/Растения/'),
    'Чай' => note.document.path.startsWith('Areas/Чай/'),
    'Аптечка' => note.document.path.startsWith('Areas/Аптечка/'),
    'Заметки' => !_isCollection(note.document.path),
    'Файлы' || 'В облаке' || 'Файлы офлайн' => false,
    _ => true,
  };

  bool _isCollection(String path) =>
      path.startsWith('Areas/Книги/') ||
      path.startsWith('Areas/Recipes/') ||
      path.startsWith('Areas/Растения/') ||
      path.startsWith('Areas/Чай/') ||
      path.startsWith('Areas/Аптечка/');

  int _compareNotes(ParsedNote a, ParsedNote b) => switch (_sort) {
    _VaultSort.nameAsc => _title(a).compareTo(_title(b)),
    _VaultSort.nameDesc => _title(b).compareTo(_title(a)),
    _VaultSort.modifiedDesc => _thenTitle(
      b.document.modifiedAt.compareTo(a.document.modifiedAt),
      a,
      b,
    ),
    _VaultSort.modifiedAsc => _thenTitle(
      a.document.modifiedAt.compareTo(b.document.modifiedAt),
      a,
      b,
    ),
    _VaultSort.createdDesc => _thenTitle(
      _created(b).compareTo(_created(a)),
      a,
      b,
    ),
    _VaultSort.createdAsc => _thenTitle(
      _created(a).compareTo(_created(b)),
      a,
      b,
    ),
    _VaultSort.ratingDesc => _thenTitle(_rating(b).compareTo(_rating(a)), a, b),
    _VaultSort.category => _thenTitle(
      _categoryRank(a.document.path).compareTo(_categoryRank(b.document.path)),
      a,
      b,
    ),
  };

  int _compareFiles(VaultDocument a, VaultDocument b) => switch (_sort) {
    _VaultSort.nameAsc => a.path.toLowerCase().compareTo(b.path.toLowerCase()),
    _VaultSort.nameDesc => b.path.toLowerCase().compareTo(a.path.toLowerCase()),
    _VaultSort.createdAsc ||
    _VaultSort.modifiedAsc => a.modifiedAt.compareTo(b.modifiedAt),
    _VaultSort.createdDesc ||
    _VaultSort.modifiedDesc => b.modifiedAt.compareTo(a.modifiedAt),
    _VaultSort.ratingDesc ||
    _VaultSort.category => a.path.toLowerCase().compareTo(b.path.toLowerCase()),
  };

  String _title(ParsedNote note) =>
      (note.frontmatter['title']?.toString() ?? note.title).toLowerCase();

  DateTime _created(ParsedNote note) => note.date ?? note.document.modifiedAt;

  double _rating(ParsedNote note) =>
      double.tryParse(
        note.frontmatter['rating']?.toString().replaceAll(',', '.') ?? '',
      ) ??
      -1;

  int _thenTitle(int result, ParsedNote a, ParsedNote b) =>
      result == 0 ? _title(a).compareTo(_title(b)) : result;

  int _categoryRank(String path) {
    if (path.startsWith('Areas/Книги/')) return 0;
    if (path.startsWith('Areas/Recipes/')) return 1;
    if (path.startsWith('Areas/Растения/')) return 2;
    if (path.startsWith('Areas/Чай/')) return 3;
    if (path.startsWith('Areas/Аптечка/')) return 4;
    return 5;
  }

  void _open(ParsedNote note) => Navigator.of(
    context,
  ).push(MaterialPageRoute(builder: (_) => NoteScreen(note: note)));
}

/// Do not leave a snapshot of the previous profile visible above a lock screen.
class _VaultPickerGuard extends ConsumerWidget{
  const _VaultPickerGuard({required this.store,required this.profile,required this.child});
  final Object? store;
  final String? profile;
  final Widget child;
  @override
  Widget build(BuildContext context,WidgetRef ref){
    final vault=ref.watch(vaultControllerProvider),sync=ref.watch(syncControllerProvider);
    final session=ref.watch(sessionControllerProvider);
    if(session.locked||!identical(vault.ready?vault.store:null,store)||sync.activeProfile?.id!=profile){
      WidgetsBinding.instance.addPostFrameCallback((_){
        if(context.mounted&&ModalRoute.of(context)?.isCurrent==true)Navigator.of(context).pop();
      });
      return const SizedBox.shrink();
    }
    return child;
  }
}

class _VaultTagPicker extends StatefulWidget{
  const _VaultTagPicker({required this.facets,required this.selected});
  final List<VaultTagFacet> facets;
  final VaultTagFilter? selected;
  @override
  State<_VaultTagPicker> createState()=>_VaultTagPickerState();
}

class _VaultTagPickerState extends State<_VaultTagPicker>{
  var _query='';
  late bool _nested=widget.selected?.includeNested??false;
  @override
  Widget build(BuildContext context){
    final query=_query.trim().toLowerCase().replaceFirst('#','');
    final matches=widget.facets.where((facet)=>facet.tag.contains(query)).toList();
    return Dialog(child:ConstrainedBox(
      constraints:const BoxConstraints(maxWidth:480,maxHeight:500),
      child:Padding(padding:const EdgeInsets.all(14),child:Column(mainAxisSize:MainAxisSize.min,children:[
        Text('Теги',style:Theme.of(context).textTheme.titleLarge),
        const SizedBox(height:8),
        TextField(decoration:const InputDecoration(hintText:'Найти тег',prefixIcon:Icon(Icons.search)),
          onChanged:(value)=>setState(()=>_query=value)),
        CheckboxListTile(
          dense:true,contentPadding:EdgeInsets.zero,
          title:const Text('Включать вложенные теги'),
          value:_nested,onChanged:(value)=>setState(()=>_nested=value??false)),
        Flexible(child:matches.isEmpty
          ? const Center(child:Text('Нет подходящих тегов'))
          : ListView.builder(shrinkWrap:true,itemCount:matches.length,itemBuilder:(context,index){
              final facet=matches[index];
              return ListTile(dense:true,contentPadding:EdgeInsets.zero,
                title:Text('#${facet.tag}',maxLines:2,overflow:TextOverflow.ellipsis),
                subtitle:Text('${facet.exactCount} точно · ${facet.nestedCount} с вложенными'),
                selected:widget.selected?.tag==facet.tag&&widget.selected?.includeNested==_nested,
                enabled:_nested||facet.exactCount>0,
                onTap:()=>Navigator.of(context).pop(VaultTagFilter(facet.tag,includeNested:_nested)));
            })),
        Align(alignment:Alignment.centerRight,child:TextButton(onPressed:()=>Navigator.of(context).pop(),child:const Text('Отмена'))),
      ])),
    ));
  }
}

class _VaultFolderPicker extends StatefulWidget {
  const _VaultFolderPicker({required this.folders,required this.counts,required this.selected});
  final List<String> folders;
  final Map<String,int> counts;
  final String selected;
  @override
  State<_VaultFolderPicker> createState()=>_VaultFolderPickerState();
}

class _VaultFolderPickerState extends State<_VaultFolderPicker>{
  var _query='';
  late String _browsePath;
  @override
  void initState(){
    super.initState();
    _browsePath=widget.folders.contains(widget.selected)?widget.selected:'';
  }
  String _parent(String path){
    final slash=path.lastIndexOf('/');
    return slash<0?'':path.substring(0,slash);
  }
  @override
  Widget build(BuildContext context){
    final search=_query.trim().toLowerCase();
    final searching=search.isNotEmpty;
    final matches=widget.folders.where((folder)=>searching
      ? folder.toLowerCase().contains(search)
      : _parent(folder)==_browsePath).toList();
    final selected=widget.selected;
    return Dialog(child:ConstrainedBox(
      constraints:const BoxConstraints(maxWidth:480,maxHeight:500),
      child:Padding(padding:const EdgeInsets.all(14),child:Column(mainAxisSize:MainAxisSize.min,children:[
        Text('Папка',style:Theme.of(context).textTheme.titleLarge),
        const SizedBox(height:8),
        TextField(key:const ValueKey('vault-folder-search'),decoration:const InputDecoration(hintText:'Найти папку',prefixIcon:Icon(Icons.search)),
          onChanged:(value)=>setState(()=>_query=value)),
        const SizedBox(height:8),
        ListTile(dense:true,contentPadding:EdgeInsets.zero,title:const Text('Все папки'),selected:selected.isEmpty,
          leading:const Icon(Icons.folder_open_outlined),onTap:()=>Navigator.of(context).pop('')),
        if(!searching && _browsePath.isNotEmpty)
          Row(children:[
            IconButton(tooltip:'На уровень выше',icon:const Icon(Icons.arrow_upward),
              onPressed:()=>setState(()=>_browsePath=_parent(_browsePath))),
            Expanded(child:Text(_browsePath,maxLines:2,overflow:TextOverflow.ellipsis,
              style:Theme.of(context).textTheme.labelLarge)),
          ]),
        Flexible(child:matches.isEmpty
          ? Center(child:Text(searching?'Нет подходящих папок':'Нет вложенных папок'))
          : ListView.builder(shrinkWrap:true,itemCount:matches.length,itemBuilder:(context,index){
              final folder=matches[index];
              final name=searching?folder:folder.split('/').last;
              final hasChildren=widget.folders.any((item)=>_parent(item)==folder);
              final count=widget.counts[folder]??0;
              return ListTile(
                dense:true,contentPadding:EdgeInsets.zero,
                leading:const Icon(Icons.folder_outlined),
                title:Text(name,maxLines:2,overflow:TextOverflow.ellipsis),
                subtitle:Text('$count объектов'),
                selected:selected==folder,
                trailing:!searching&&hasChildren?const Icon(Icons.chevron_right):null,
                onTap:()=>searching||!hasChildren
                  ? Navigator.of(context).pop(folder)
                  : setState(()=>_browsePath=folder),
              );
            })),
        if(!searching && _browsePath.isNotEmpty)
          FilledButton.tonalIcon(
            key:const ValueKey('vault-folder-select-current'),
            icon:const Icon(Icons.check),
            label:const Text('Выбрать текущую папку'),
            onPressed:()=>Navigator.of(context).pop(_browsePath)),
        Align(alignment:Alignment.centerRight,child:TextButton(onPressed:()=>Navigator.of(context).pop(),child:const Text('Отмена'))),
      ])),
    ));
  }
}

class _VaultFilterBar extends StatelessWidget {
  const _VaultFilterBar({
    required this.categories,
    required this.category,
    required this.sort,
    required this.onCategory,
    required this.onSort,
  });
  final List<String> categories;
  final String category;
  final _VaultSort sort;
  final ValueChanged<String> onCategory;
  final ValueChanged<_VaultSort> onSort;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final strip = _CategoryStrip(
        categories: categories,
        selected: category,
        onSelected: onCategory,
      );
      final sortButton = _VaultSortButton(value: sort, onSelected: onSort);
      if (constraints.maxWidth < 430) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            strip,
            const SizedBox(height: 6),
            Align(alignment: Alignment.centerRight, child: sortButton),
          ],
        );
      }
      return Row(
        children: [
          Expanded(child: strip),
          const SizedBox(width: 8),
          sortButton,
        ],
      );
    },
  );
}

class _CategoryStrip extends StatelessWidget {
  const _CategoryStrip({
    required this.categories,
    required this.selected,
    required this.onSelected,
  });
  final List<String> categories;
  final String selected;
  final ValueChanged<String> onSelected;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    child: Row(
      children: categories
          .map(
            (category) => Padding(
              padding: const EdgeInsets.only(right: 8),
              child: ChoiceChip(
                label: Text(category),
                selected: selected == category,
                onSelected: (_) => onSelected(category),
              ),
            ),
          )
          .toList(growable: false),
    ),
  );
}

class _VaultSortButton extends StatelessWidget {
  const _VaultSortButton({required this.value, required this.onSelected});
  final _VaultSort value;
  final ValueChanged<_VaultSort> onSelected;

  @override
  Widget build(BuildContext context) => PopupMenuButton<_VaultSort>(
    tooltip: 'Сортировка',
    initialValue: value,
    onSelected: onSelected,
    itemBuilder: (context) => _VaultSort.values
        .map(
          (item) => PopupMenuItem(
            value: item,
            child: Row(
              children: [
                SizedBox(width: 28, child: Icon(item.icon, size: 19)),
                Expanded(child: Text(item.label)),
                if (item == value) const Icon(Icons.check, size: 18),
              ],
            ),
          ),
        )
        .toList(growable: false),
    child: Container(
      constraints: const BoxConstraints(maxWidth: 230),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: BoxDecoration(
        border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.sort, size: 20),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              value.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const SizedBox(width: 4),
          const Icon(Icons.arrow_drop_down, size: 20),
        ],
      ),
    ),
  );
}

enum _VaultSort {
  modifiedDesc('Сначала недавно изменённые', Icons.update),
  modifiedAsc('Сначала давно изменённые', Icons.history),
  nameAsc('Название: А — Я', Icons.sort_by_alpha),
  nameDesc('Название: Я — А', Icons.sort_by_alpha),
  createdDesc('Сначала новые', Icons.calendar_month),
  createdAsc('Сначала старые', Icons.calendar_today_outlined),
  ratingDesc('Сначала с высоким рейтингом', Icons.star_outline),
  category('По типу коллекции', Icons.category_outlined);

  const _VaultSort(this.label, this.icon);
  final String label;
  final IconData icon;
}

class _EntityCard extends ConsumerWidget {
  const _EntityCard({required this.note, required this.onTap});
  final ParsedNote note;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final kind = _kind(note.document.path);
    final details = _details(note, kind);
    final image = _image(note, kind);
    final compact=MediaQuery.sizeOf(context).width<300;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Row(
          children: [
            SizedBox(
              width: compact?52:92,
              height: double.infinity,
              child: image == null
                  ? ColoredBox(
                      color: Theme.of(context).colorScheme.secondaryContainer,
                      child: Icon(entityKindIcon(kind), size: 38),
                    )
                  : CachedVaultImage(
                      source: image,
                      notePath: note.document.path,
                      fit: BoxFit.cover,
                      placeholder: Icon(entityKindIcon(kind), size: 38),
                    ),
            ),
            Expanded(
              child: Padding(
                padding: EdgeInsets.all(compact?10:14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _label(kind),
                      maxLines:1,overflow:TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.labelMedium,
                    ),
                    const SizedBox(height: 5),
                    Text(
                      note.frontmatter['title']?.toString() ?? note.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const Spacer(),
                    Text(details, maxLines: 2, overflow: TextOverflow.ellipsis),
                    if (note.tags.isNotEmpty) ...[
                      const SizedBox(height: 5),
                      Text(
                        note.tags.take(3).map((tag) => '#$tag').join(' '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.labelSmall,
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  NativeEntityKind _kind(String path) {
    if (path.startsWith('Areas/Книги/')) return NativeEntityKind.book;
    if (path.startsWith('Areas/Recipes/')) return NativeEntityKind.recipe;
    if (path.startsWith('Areas/Растения/')) return NativeEntityKind.plant;
    if (path.startsWith('Areas/Чай/')) return NativeEntityKind.tea;
    if (path.startsWith('Areas/Аптечка/')) return NativeEntityKind.medicine;
    return NativeEntityKind.note;
  }

  String _label(NativeEntityKind kind) => nativeEntityDefinitions
      .firstWhere((item) => item.kind == kind)
      .label
      .toUpperCase();

  String _details(ParsedNote note, NativeEntityKind kind) => switch (kind) {
    NativeEntityKind.book => [
      note.frontmatter['author'],
      note.frontmatter['status'],
      note.frontmatter['rating'] == null
          ? null
          : '★ ${note.frontmatter['rating']}',
    ].whereType<Object>().join(' · '),
    NativeEntityKind.recipe =>
      '${note.frontmatter['difficulty'] ?? '—'} · ${note.frontmatter['total_time'] ?? '—'} мин · ${note.frontmatter['servings'] ?? '—'} порц.',
    NativeEntityKind.plant =>
      note.frontmatter['Латинское название']?.toString() ?? 'Карточка ухода',
    NativeEntityKind.tea =>
      '${note.frontmatter['category'] ?? 'Чай'} · ${note.frontmatter['origin'] ?? ''}',
    NativeEntityKind.medicine =>
      '${note.frontmatter['dosage'] ?? ''} · остаток ${note.frontmatter['remainder'] ?? '—'}${note.frontmatter['active'] == true ? ' · принимаю' : ''}',
    NativeEntityKind.note => note.document.path,
  };

  String? _image(ParsedNote note, NativeEntityKind kind) => switch (kind) {
    NativeEntityKind.book => note.frontmatter['cover']?.toString(),
    NativeEntityKind.plant => note.frontmatter['Фото']?.toString(),
    NativeEntityKind.tea => note.frontmatter['image']?.toString(),
    _ => null,
  };
}

enum _OfflineFileAction { download, pin, unpin }

class _FileCard extends ConsumerWidget {
  const _FileCard({required this.file});
  final VaultDocument file;

  Future<void> _act(
    BuildContext context,
    WidgetRef ref,
    _OfflineFileAction action,
    EncryptedObjectStore expectedStore,
  ) async {
    final sync = ref.read(syncControllerProvider);
    try {
      if (action == _OfflineFileAction.download) {
        await sync.downloadAttachment(file.path,expectedStore:expectedStore);
      } else if (action == _OfflineFileAction.pin) {
        await sync.downloadAttachment(file.path,pin:true,expectedStore:expectedStore);
      } else {
        await sync.setAttachmentPinned(file.path,false,expectedStore:expectedStore);
      }
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            action == _OfflineFileAction.unpin
                ? 'Закрепление снято, локальная копия сохранена'
                : 'Файл доступен офлайн',
          ),
        ),
      );
    } catch (error) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Не удалось выполнить операцию: $error')),
      );
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sync = ref.watch(syncControllerProvider);
    final vault=ref.watch(vaultControllerProvider);
    final store=vault.ready?vault.store:null;
    final pinned =
        sync.currentAttachmentPolicy?.pinnedPaths.contains(file.path) == true;
    final selectable =
        AttachmentPolicy.isAttachment(file.path) &&
        sync.activeProfile != null &&
        store!=null&&
        !sync.busy;
    return Card(
      child: InkWell(
        onTap: file.remoteOnly
            ? (selectable?()=>_act(context,ref,_OfflineFileAction.download,store):null)
            : (store==null?null:()=>Navigator.of(context).push(MaterialPageRoute(builder:(_)=>AttachmentInspectorScreen(file:file,expectedStore:store)))),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    file.remoteOnly
                        ? Icons.cloud_outlined
                        : pinned
                        ? Icons.push_pin_outlined
                        : Icons.offline_pin_outlined,
                    size: 22,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      file.remoteOnly
                          ? (pinned ? 'Загрузка в планах' : 'В облаке')
                          : (pinned ? 'Закреплено' : 'Офлайн'),
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.labelMedium,
                    ),
                  ),
                  if (AttachmentPolicy.isAttachment(file.path))
                    PopupMenuButton<_OfflineFileAction>(
                      enabled: selectable,
                      tooltip: 'Доступность вложения',
                      onSelected: (action) {if(store!=null)_act(context,ref,action,store);},
                      itemBuilder: (_) => [
                        if (file.remoteOnly)
                          const PopupMenuItem(
                            value: _OfflineFileAction.download,
                            child: Text('Загрузить'),
                          ),
                        if (!pinned)
                          const PopupMenuItem(
                            value: _OfflineFileAction.pin,
                            child: Text('Закрепить офлайн'),
                          ),
                        if (pinned)
                          const PopupMenuItem(
                            value: _OfflineFileAction.unpin,
                            child: Text('Снять закрепление'),
                          ),
                      ],
                    ),
                ],
              ),
              const Spacer(),
              Text(
                file.path.split('/').last,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.titleMedium,
              ),
              Text(file.path, maxLines: 1, overflow: TextOverflow.ellipsis),
            ],
          ),
        ),
      ),
    );
  }
}
