import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/crypto/encrypted_object_store.dart';
import '../../core/vault/vault_models.dart';
import '../projects/project_forms.dart';
import '../vault/note_screen.dart';
import 'capture_bridge.dart';
import 'capture_model.dart';
import 'capture_templates.dart';
import '../../core/vault/workspace_navigation.dart';

/// Route returns true once the request is explicitly handled or dismissed.
/// A lock or profile change leaves external requests queued for later.
Future<bool> handleCaptureRequest(
  BuildContext context,
  WidgetRef ref,
  QuickCaptureBridge bridge,
  CaptureRequest request,
) async {
  if (!_canOpen(ref)) return false;
  switch (request.kind) {
    case CaptureKind.note:
      return showQuickNote(
        context,
        initialTitle: request.title,
        initialText: request.text,
        shared: request.title.isNotEmpty || request.text.isNotEmpty,
      );
    case CaptureKind.task:
      // Preserve the existing Android Process Text -> task composer behavior.
      final projects = ref
          .read(vaultControllerProvider)
          .index
          .projects
          .map((note) => note.frontmatter['project']?.toString() ?? note.title)
          .toList(growable: false);
      final active = ref.read(sessionControllerProvider).activeProfileId;
      return _pushGuarded(
        context,
        profileId: active,
        store: _captureStore(ref),
        child: CreateTaskScreen(
          projects: projects,
          initialTitle: request.text.trim(),
        ),
      );
    case CaptureKind.scan:
      await openQrScanner(context, ref, bridge);
      return true;
    case CaptureKind.qr:
      return openCollectionQr(context, ref, request.text);
    case CaptureKind.error:
      _message(context, request.text);
      return true;
  }
}

bool _canOpen(WidgetRef ref) {
  final session = ref.read(sessionControllerProvider);
  return session.initialized &&
      !session.locked &&
      (session.activeProfile != null || session.localWorkspaceActive);
}

EncryptedObjectStore? _captureStore(WidgetRef ref) {
  final vault = ref.read(vaultControllerProvider);
  return vault.ready ? vault.store : null;
}

bool _sameWorkspace(WidgetRef ref, String? profileId, EncryptedObjectStore? store) {
  final vault = ref.read(vaultControllerProvider);
  return _canOpen(ref) && ref.read(sessionControllerProvider).activeProfileId == profileId &&
      (store == null ? !vault.ready : vault.ready && identical(vault.store, store));
}

void _message(BuildContext context, String message) {
  if (!context.mounted) return;
  ScaffoldMessenger.maybeOf(
    context,
  )?.showSnackBar(SnackBar(content: Text(message)));
}

enum _QuickAction { note, scan, paste, command }

Future<bool> showQuickActions(
  BuildContext context,
  WidgetRef ref,
  QuickCaptureBridge bridge,
) async {
  if (!_canOpen(ref)) return false;
  final action = await showModalBottomSheet<_QuickAction>(
    context: context,
    showDragHandle: true,
    builder: (context) => SafeArea(
      child: Wrap(
        children: [
          ListTile(
            leading: const Icon(Icons.search),
            title: const Text('Командный центр'),
            subtitle: const Text('Найти заметку или действие'),
            onTap: () => Navigator.pop(context, _QuickAction.command),
          ),
          ListTile(
            leading: const Icon(Icons.note_add_outlined),
            title: const Text('Быстрая заметка'),
            subtitle: const Text('Сохранить во входящие'),
            onTap: () => Navigator.pop(context, _QuickAction.note),
          ),
          if (bridge.available)
            ListTile(
              leading: const Icon(Icons.qr_code_scanner),
              title: const Text('Сканировать QR'),
              subtitle: const Text('Открыть карточку растения или паука'),
              onTap: () => Navigator.pop(context, _QuickAction.scan),
            ),
          ListTile(
            leading: const Icon(Icons.link),
            title: const Text('Ввести ссылку QR'),
            subtitle: const Text('Открытие карточки без камеры и интернета'),
            onTap: () => Navigator.pop(context, _QuickAction.paste),
          ),
          const SizedBox(height: 8),
        ],
      ),
    ),
  );
  if (!context.mounted || !_canOpen(ref)) return false;
  switch (action) {
    case _QuickAction.note:
      await showQuickNote(context);
    case _QuickAction.scan:
      await openQrScanner(context, ref, bridge);
    case _QuickAction.paste:
      await _pasteQr(context, ref);
    case _QuickAction.command:
      return true;
    case null:
      return false;
  }
  return false;
}

Future<void> openQrScanner(
  BuildContext context,
  WidgetRef ref,
  QuickCaptureBridge bridge,
) async {
  if (!_canOpen(ref)) return;
  if (!bridge.available) {
    await _pasteQr(context, ref);
    return;
  }
  try {
    await bridge.startQrScanner();
  } on PlatformException catch (exception) {
    if (!context.mounted) return;
    _message(context, exception.message ?? 'Камера недоступна');
    await _pasteQr(context, ref);
  } on MissingPluginException {
    if (!context.mounted) return;
    await _pasteQr(context, ref);
  }
}

Future<void> _pasteQr(BuildContext context, WidgetRef ref) async {
  final profile = ref.read(sessionControllerProvider).activeProfileId;
  final store = _captureStore(ref);
  final raw = await showDialog<String>(
    context: context,
    builder: (_) => const _PasteQrDialog(),
  );
  if (raw != null && context.mounted && _sameWorkspace(ref, profile, store)) {
    await openCollectionQr(context, ref, raw);
  }
}

class _PasteQrDialog extends StatefulWidget {
  const _PasteQrDialog();
  @override
  State<_PasteQrDialog> createState() => _PasteQrDialogState();
}
class _PasteQrDialogState extends State<_PasteQrDialog> {
  final _controller = TextEditingController();
  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }
  Future<void> _paste() async {
    final clipboard = await Clipboard.getData(Clipboard.kTextPlain);
    if (mounted && clipboard?.text != null) {
      _controller.text = clipboard!.text!;
    }
  }
  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Ссылка QR'),
    content: TextField(controller:_controller,autofocus:true,keyboardType:TextInputType.url,
      decoration:const InputDecoration(hintText:'obsidian://open?...'),
      onSubmitted:(value)=>Navigator.pop(context,value)),
    actions:[
      TextButton(onPressed:_paste,child:const Text('Вставить')),
      TextButton(onPressed:()=>Navigator.pop(context),child:const Text('Отмена')),
      FilledButton(onPressed:()=>Navigator.pop(context,_controller.text),child:const Text('Открыть')),
    ],
  );
}

Future<bool> openCollectionQr(
  BuildContext context,
  WidgetRef ref,
  String raw,
) async {
  if (!_canOpen(ref)) return false;
  final target = parseObsidianQr(raw);
  if (target == null) {
    _message(context, 'Это не поддерживаемая локальная QR-метка Obsidian');
    return true;
  }
  final session = ref.read(sessionControllerProvider);
  final profile = session.activeProfile;
  final profileId = session.activeProfileId;
  final store = _captureStore(ref);
  final profileName = profile?.name ?? 'Локальное хранилище';
  final aliases = <String>{
    if (profile != null) ...[
      profile.name.toLowerCase(),
      ...profile.baseUrl.pathSegments
          .where((x) => x.isNotEmpty)
          .map((x) => x.toLowerCase()),
    ],
  };
  if (!aliases.contains(target.vault.toLowerCase())) {
    final accept = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Другое имя хранилища'),
        content: Text(
          'Метка указывает на «${target.vault}», сейчас открыто «$profileName». '
          'Искать эту карточку только в текущем хранилище?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Отмена'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Искать здесь'),
          ),
        ],
      ),
    );
    if (!context.mounted || !_sameWorkspace(ref, profileId, store)) {
      return false;
    }
    if (accept != true) return true;
  }
  final result = resolveCollectionQr(
    target,
    ref.read(vaultControllerProvider).index.notes,
  );
  switch (result.status) {
    case QrLookupStatus.found:
      return _pushGuarded(
        context,
        profileId: profileId,
        store: store,
        child: NoteScreen(note: result.note!),
      );
    case QrLookupStatus.missing:
      _message(context, target.specimenId == null ? 'Карточка недоступна офлайн или перемещена' : 'Карточка с этим ID недоступна в хранилище');
    case QrLookupStatus.ambiguous:
      _message(
        context,
        target.specimenId == null ? 'Имя карточки не уникально. Создайте QR с полным путём.' : 'ID карточки не уникален. Проверьте идентификаторы особей.',
      );
    case QrLookupStatus.unsupported:
      _message(context, 'Метка не относится к карточкам растений или пауков');
  }
  return true;
}

Future<bool> _pushGuarded(
  BuildContext context, {
  required String? profileId,
  required EncryptedObjectStore? store,
  required Widget child,
}) async {
  final deferred = await Navigator.of(context).push<bool>(
    MaterialPageRoute(
      builder: (_) => _UnlockedCaptureRoute(profileId: profileId, store:store, child: child),
    ),
  );
  return deferred != false;
}

/// Never leave a newly introduced capture route displaying private content
/// while the app is locked or the selected vault has changed.
class _UnlockedCaptureRoute extends ConsumerWidget {
  const _UnlockedCaptureRoute({required this.profileId, required this.store, required this.child});

  final String? profileId;
  final EncryptedObjectStore? store;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(sessionControllerProvider);
    ref.watch(vaultControllerProvider);
    if (_sameWorkspace(ref,profileId,store)) return child;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (context.mounted && ModalRoute.of(context)?.isCurrent == true) {
        Navigator.of(context).pop(false);
      }
    });
    return const Scaffold(body: Center(child: Text('Хранилище заблокировано')));
  }
}

Future<bool> showQuickNote(
  BuildContext context, {
  String initialTitle = '',
  String initialText = '',
  bool shared = false,
}) async {
  final handled = await Navigator.of(context).push<bool>(
    MaterialPageRoute(
      builder: (_) => _QuickNoteScreen(
        initialTitle: initialTitle,
        initialText: initialText,
        shared: shared,
      ),
    ),
  );
  return handled != false;
}

class _QuickNoteScreen extends ConsumerStatefulWidget {
  const _QuickNoteScreen({
    required this.initialTitle,
    required this.initialText,
    required this.shared,
  });

  final String initialTitle;
  final String initialText;
  final bool shared;

  @override
  ConsumerState<_QuickNoteScreen> createState() => _QuickNoteScreenState();
}

class _QuickNoteScreenState extends ConsumerState<_QuickNoteScreen> {
  final _form = GlobalKey<FormState>();
  late final _title = TextEditingController(
    text: suggestCaptureTitle(widget.initialTitle, widget.initialText),
  );
  late final _body = TextEditingController(text: widget.initialText);
  late final _profile = ref.read(sessionControllerProvider).activeProfileId;
  late final _originStore = _captureStore(ref);
  DateTime? _created;
  String _folder=quickNoteInbox;
  String? _savedPath;
  var _saving = false;
  var _loadingTemplate=false;
  String? _error;

  @override
  void dispose() {
    _title.dispose();
    _body.dispose();
    super.dispose();
  }

  bool _folderAvailable(String folder)=>quickNoteFolders(
    ref.read(vaultControllerProvider).index.notes).contains(folder);

  void _deferIfUnavailable(){
    WidgetsBinding.instance.addPostFrameCallback((_){
      if(mounted&&!_saving&&!_loadingTemplate&&!_sameWorkspace(ref,_profile,_originStore)&&
          ModalRoute.of(context)?.isCurrent==true){
        Navigator.of(context).pop(false);
      }
    });
  }

  Future<void> _chooseFolder()async{
    if(_saving||_loadingTemplate||_originStore==null||!_sameWorkspace(ref,_profile,_originStore))return;
    final folders=quickNoteFolders(ref.read(vaultControllerProvider).index.notes);
    final selected=await showDialog<String>(context:context,
      builder:(_)=>_CaptureDialogGuard(profile:_profile,store:_originStore,
        child:_QuickNoteFolderPicker(folders:folders,selected:_folder)));
    if(!mounted)return;
    if(!_sameWorkspace(ref,_profile,_originStore)){_deferIfUnavailable();return;}
    if(selected==null)return;
    if(!_folderAvailable(selected)){
      setState(()=>_error='Выбранная папка больше недоступна. Выберите другую.');
      return;
    }
    setState((){
      if(_folder!=selected){_folder=selected;_savedPath=null;}
      _error=null;
    });
  }

  Future<void> _chooseTemplate()async{
    if(widget.shared||_saving||_loadingTemplate||_originStore==null||
        !_sameWorkspace(ref,_profile,_originStore)){
      return;
    }
    final vault=ref.read(vaultControllerProvider);
    final at=_created??DateTime.now();
    final choices=quickTemplateChoices(vault.index.notes,title:_title.text,at:at);
    final selected=await showDialog<QuickTemplateChoice>(context:context,
      builder:(_)=>_CaptureDialogGuard(profile:_profile,store:_originStore,
        child:_QuickTemplatePicker(choices:choices)));
    if(!mounted)return;
    if(!_sameWorkspace(ref,_profile,_originStore)){_deferIfUnavailable();return;}
    if(selected==null||!selected.available)return;
    setState((){_loadingTemplate=true;_error=null;});
    try{
      final live=await vault.read(selected.path);
      if(!mounted||!_sameWorkspace(ref,_profile,_originStore))return;
      final indexed=vault.index.byPath(selected.path);
      if(live==null||live.remoteOnly||live.metadataOnly||live.text!=selected.source||
          indexed==null||!workspaceNoteVisible(indexed)||indexed.document.text!=selected.source){
        throw StateError('Шаблон изменился или больше недоступен. Откройте предпросмотр заново.');
      }
      _created??=at;
      _body.text=appendQuickTemplate(_body.text,selected.body);
    }catch(error){
      if(mounted)setState(()=>_error=error.toString());
    }finally{
      if(mounted){setState(()=>_loadingTemplate=false);_deferIfUnavailable();}
    }
  }

  Future<void> _save() async {
    if (_saving || _loadingTemplate || !_form.currentState!.validate()) return;
    if (_originStore == null || !_sameWorkspace(ref,_profile,_originStore)) return;
    setState(() {
      _saving=true;
      _error=null;
    });
    try {
      if(!_folderAvailable(_folder))throw StateError('Выбранная папка больше недоступна. Выберите другую.');
      final draft = QuickNoteDraft(title:_title.text,body:_body.text,
        created:_created ??= DateTime.now(),shared:widget.shared,folder:_folder);
      final vault=ref.read(vaultControllerProvider);
      final sync=ref.read(syncControllerProvider);
      var path=_savedPath??draft.path;
      var suffix=2;
      for(var attempt=0;attempt<1000;attempt++){
        if(!mounted||!_sameWorkspace(ref,_profile,_originStore))return;
        if(!_folderAvailable(draft.folder))throw StateError('Выбранная папка больше недоступна. Выберите другую.');
        final existing=await vault.read(path);
        if(!mounted||!_sameWorkspace(ref,_profile,_originStore))return;
        if(!_folderAvailable(draft.folder))throw StateError('Выбранная папка больше недоступна. Выберите другую.');
        if(existing!=null){
          if(existing.text==draft.markdown){
            if(mounted)Navigator.of(context).pop(true);
            return;
          }
          path=draft.path.replaceFirst(RegExp(r'\.md$'),'-${suffix++}.md');
          continue;
        }
        _savedPath=path;
        try{
          await sync.saveNewNoteQueued(path,draft.markdown,expectedStore:_originStore);
          if(mounted)Navigator.of(context).pop(true);
          return;
        }on NoteRevisionChanged{
          // A note may have appeared after our lookup. Read that exact path
          // again and retry under a unique name rather than replacing it.
          continue;
        }
      }
      throw StateError('Не удалось подобрать свободное имя заметки');
    }catch(exception){
      if(mounted)setState(()=>_error='Не удалось сохранить заметку: $exception');
    }finally{
      if(mounted)setState(()=>_saving=false);
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(sessionControllerProvider);
    ref.watch(vaultControllerProvider);
    if (_originStore == null || !_sameWorkspace(ref,_profile,_originStore)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !_saving && !_loadingTemplate && ModalRoute.of(context)?.isCurrent == true) {
          Navigator.of(context).pop(false);
        }
      });
      return const Scaffold(
        body: Center(child: Text('Хранилище заблокировано')),
      );
    }
    return PopScope(
      canPop: !_saving&&!_loadingTemplate,
      child: Scaffold(
        appBar: AppBar(title: const Text('Быстрая заметка')),
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 680),
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  Form(
                    key: _form,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        ListTile(
                          contentPadding:EdgeInsets.zero,
                          leading:const Icon(Icons.folder_outlined),
                          title:const Text('Папка заметки'),
                          subtitle:Text(_folder,maxLines:2,overflow:TextOverflow.ellipsis),
                          trailing:const Icon(Icons.chevron_right),
                          onTap:_saving||_loadingTemplate?null:_chooseFolder,
                        ),
                        const SizedBox(height: 12),
                        TextFormField(
                          controller: _title,
                          enabled: !_saving&&!_loadingTemplate,
                          autofocus: _title.text.isEmpty,
                          maxLength: quickNoteMaxTitle,
                          textInputAction: TextInputAction.next,
                          decoration: const InputDecoration(
                            labelText: 'Название',
                          ),
                          validator: (value) =>
                              normalizeCaptureTitle(value ?? '').isEmpty
                              ? 'Введите название'
                              : null,
                        ),
                        if(!widget.shared)...[
                          const SizedBox(height:8),
                          OutlinedButton.icon(
                            onPressed:_saving||_loadingTemplate?null:_chooseTemplate,
                            icon:const Icon(Icons.note_add_outlined),
                            label:Text(_loadingTemplate?'Загрузка шаблона…':'Вставить шаблон'),
                          ),
                        ],
                        const SizedBox(height: 12),
                        TextFormField(
                          controller: _body,
                          enabled: !_saving&&!_loadingTemplate,
                          minLines: 5,
                          maxLines: 14,
                          decoration: const InputDecoration(
                            labelText: 'Текст заметки',
                            alignLabelWithHint: true,
                          ),
                        ),
                        if (widget.shared) ...[
                          const SizedBox(height: 8),
                          const Text(
                            'Полученный текст сохраняется буквально. '
                            'Скрипты и ссылки из других приложений не запускаются.',
                          ),
                        ],
                        if (_error != null) ...[
                          const SizedBox(height: 12),
                          Text(
                            _error!,
                            style: TextStyle(
                              color: Theme.of(context).colorScheme.error,
                            ),
                          ),
                        ],
                        const SizedBox(height: 20),
                        FilledButton.icon(
                          onPressed: _saving||_loadingTemplate ? null : _save,
                          icon: _saving
                              ? const SizedBox.square(
                                  dimension: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Icon(Icons.save_outlined),
                          label: Text(_saving ? 'Сохранение…' : 'Сохранить'),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _QuickNoteFolderPicker extends StatefulWidget {
  const _QuickNoteFolderPicker({required this.folders,required this.selected});
  final List<String> folders;
  final String selected;
  @override
  State<_QuickNoteFolderPicker> createState()=>_QuickNoteFolderPickerState();
}
class _QuickNoteFolderPickerState extends State<_QuickNoteFolderPicker>{
  String query='';
  String _fold(String value)=>value.toLowerCase().replaceAll('ё','е');
  @override
  Widget build(BuildContext context){
    final terms=_fold(query.trim()).split(RegExp(r'\s+')).where((item)=>item.isNotEmpty).toList();
    final matches=widget.folders.where((folder)=>terms.every(_fold(folder).contains)).toList();
    return Dialog(child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:480,maxHeight:500),
      child:Padding(padding:const EdgeInsets.all(14),child:Column(mainAxisSize:MainAxisSize.min,children:[
        Text('Папка заметки',style:Theme.of(context).textTheme.titleLarge),
        const SizedBox(height:8),
        TextField(decoration:const InputDecoration(labelText:'Найти папку',prefixIcon:Icon(Icons.search)),
          onChanged:(value)=>setState(()=>query=value)),
        const SizedBox(height:6),
        Flexible(child:matches.isEmpty?const Center(child:Text('Нет подходящих папок')):
          ListView.builder(shrinkWrap:true,itemCount:matches.length,itemBuilder:(context,index){
            final folder=matches[index];
            return ListTile(dense:true,contentPadding:EdgeInsets.zero,
              title:Text(folder,maxLines:3,overflow:TextOverflow.ellipsis),
              leading:const Icon(Icons.folder_outlined),selected:folder==widget.selected,
              trailing:folder==widget.selected?const Icon(Icons.check):null,
              onTap:()=>Navigator.of(context).pop(folder));
          })),
        Align(alignment:Alignment.centerRight,child:TextButton(onPressed:()=>Navigator.of(context).pop(),child:const Text('Отмена'))),
      ])),
    ));
  }
}

class _CaptureDialogGuard extends ConsumerWidget{
  const _CaptureDialogGuard({required this.profile,required this.store,required this.child});
  final String? profile;
  final EncryptedObjectStore? store;
  final Widget child;
  @override
  Widget build(BuildContext context,WidgetRef ref){
    ref.watch(sessionControllerProvider);ref.watch(vaultControllerProvider);
    if(_sameWorkspace(ref,profile,store))return child;
    WidgetsBinding.instance.addPostFrameCallback((_){
      if(context.mounted&&ModalRoute.of(context)?.isCurrent==true){
        Navigator.of(context).pop();
      }
    });
    return const Dialog(child:Padding(padding:EdgeInsets.all(16),child:Text('Хранилище заблокировано')));
  }
}

class _QuickTemplatePicker extends StatefulWidget{
  const _QuickTemplatePicker({required this.choices});
  final List<QuickTemplateChoice> choices;
  @override
  State<_QuickTemplatePicker> createState()=>_QuickTemplatePickerState();
}
class _QuickTemplatePickerState extends State<_QuickTemplatePicker>{
  String query='';
  QuickTemplateChoice? chosen;
  @override
  Widget build(BuildContext context){
    final selected=chosen;
    final needle=query.trim().toLowerCase().replaceAll('ё','е');
    final matches=widget.choices.where((item)=>item.path.toLowerCase().replaceAll('ё','е').contains(needle)).toList();
    return Dialog(insetPadding:const EdgeInsets.symmetric(horizontal:12,vertical:20),
      child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:520,maxHeight:600),
      child:Padding(padding:const EdgeInsets.all(14),child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        Text(selected==null?'Шаблоны заметок':'Предпросмотр шаблона',style:Theme.of(context).textTheme.titleLarge),
        const SizedBox(height:8),
        if(selected==null)...[
          const Text('Статический текст из локальных шаблонов. YAML и скрипты не копируются.'),
          const SizedBox(height:8),
          TextField(decoration:const InputDecoration(labelText:'Найти шаблон',prefixIcon:Icon(Icons.search)),
            onChanged:(value)=>setState(()=>query=value)),
          const SizedBox(height:6),
          Flexible(child:matches.isEmpty?const Center(child:Text('Нет подходящих шаблонов')):
            ListView.builder(shrinkWrap:true,itemCount:matches.length,itemBuilder:(context,index){
              final item=matches[index];
              return ListTile(dense:true,contentPadding:EdgeInsets.zero,
                title:Text(item.name,maxLines:2,overflow:TextOverflow.ellipsis),
                subtitle:Tooltip(message:item.problem??item.path,child:Text(item.problem??item.path,maxLines:2,overflow:TextOverflow.ellipsis)),
                leading:MediaQuery.sizeOf(context).width<380?null:Icon(item.available?Icons.description_outlined:Icons.code_off),
                enabled:item.available,onTap:item.available?()=>setState(()=>chosen=item):null);
            })),
          Align(alignment:Alignment.centerRight,child:TextButton(onPressed:()=>Navigator.of(context).pop(),child:const Text('Отмена'))),
        ]else...[
          Text(selected.path,style:Theme.of(context).textTheme.labelSmall),
          const SizedBox(height:8),
          Flexible(child:SingleChildScrollView(child:Text(selected.body))),
          const SizedBox(height:8),
          const Text('Добавится в конец текущего текста заметки.'),
          Wrap(alignment:WrapAlignment.end,spacing:4,children:[
            TextButton(onPressed:()=>setState(()=>chosen=null),child:const Text('Назад')),
            TextButton(onPressed:()=>Navigator.of(context).pop(),child:const Text('Отмена')),
            FilledButton(onPressed:()=>Navigator.of(context).pop(selected),child:const Text('Вставить в заметку')),
          ]),
        ],
      ])),
    ));
  }
}
