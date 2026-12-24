import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../app/providers.dart';
import '../../core/crypto/encrypted_object_store.dart';
import '../../core/vault/vault_models.dart';

class AttachmentInspectorScreen extends ConsumerStatefulWidget {
  const AttachmentInspectorScreen({required this.file,this.saveCopy,this.expectedStore,super.key});
  final VaultDocument file;
  final EncryptedObjectStore? expectedStore;
  final Future<String?> Function(String name,Uint8List bytes)? saveCopy;
  @override
  ConsumerState<AttachmentInspectorScreen> createState()=>_AttachmentInspectorScreenState();
}

class _AttachmentInspectorScreenState extends ConsumerState<AttachmentInspectorScreen> {
  static const _textTypes={'txt','csv','log','json','yaml','yml','ini','xml'};
  static const _imageTypes={'jpg','jpeg','png','webp','bmp'};
  static const _textLimit=128*1024;
  static const _imageLimit=8*1024*1024;
  static const _displayLimit=20000;
  static const _copyLimit=32*1024*1024;
  EncryptedObjectStore? _store;
  int? _size;
  bool _loadingMetadata=false,_reading=false,_truncated=false,_available=true,_exporting=false,_copyInProgress=false;
  String? _text,_error;
  Uint8List? _image;

  String get _extension=>widget.file.path.split('/').last.split('.').last.toLowerCase();
  int? get _limit=>_textTypes.contains(_extension)?_textLimit:_imageTypes.contains(_extension)?_imageLimit:null;
  bool get _previewAllowed=>_available&&!widget.file.remoteOnly&&_size!=null&&_limit!=null&&_size!<=_limit!;

  bool _current(){
    if(!mounted)return false;
    final vault=ref.read(vaultControllerProvider);
    return vault.ready&&_store!=null&&identical(vault.store,_store);
  }

  @override
  void initState(){
    super.initState();
    final vault=ref.read(vaultControllerProvider);
    _store=widget.expectedStore??(vault.ready?vault.store:null);
    if(!widget.file.metadataOnly&&!widget.file.remoteOnly){
      _size=widget.file.bytes.length;
    }else if(_current()){
      _loadingMetadata=true;
      _loadMetadata();
    }
  }

  Future<void> _loadMetadata()async{
    try{
      final vault=ref.read(vaultControllerProvider);
      final catalogue=await vault.cache.listMetadata();
      if(!_current())return;
      VaultFileMetadata? file;
      for(final entry in catalogue){if(entry.path==widget.file.path){file=entry;break;}}
      setState((){
        _size=file?.size;
        _available=file!=null&&!file.remoteOnly;
        if(file==null){_error='Локальный файл больше не найден';}
        else if(file.remoteOnly){_error='Файл больше не находится в локальном кеше';}
      });
    }catch(_){
      if(_current())setState(()=>_error='Не удалось прочитать сведения о файле');
    }finally{
      if(_current())setState(()=>_loadingMetadata=false);
    }
  }

  bool get _copyAllowed=>_available&&!widget.file.remoteOnly&&_size!=null&&_size!>0&&_size!<=_copyLimit;

  Future<void> _exportCopy()async{
    if(!_current()||!_copyAllowed||_reading||_exporting||_loadingMetadata)return;
    setState(()=>_exporting=true);
    try{
      final confirmed=await showDialog<bool>(context:context,builder:(context)=>AlertDialog(
        title:const Text('Сохранить копию'),
        content:const Text('Создать незашифрованную копию файла вне Vellum? Вы сами выберете место сохранения. Исходный файл не изменится.'),
        actions:[
          TextButton(onPressed:()=>Navigator.pop(context,false),child:const Text('Отмена')),
          FilledButton(onPressed:()=>Navigator.pop(context,true),child:const Text('Сохранить')),
        ],
      ));
      if(confirmed!=true||!_current())return;
      setState(()=>_copyInProgress=true);
      final file=await ref.read(vaultControllerProvider).read(widget.file.path);
      if(!_current())return;
      if(file==null||file.path!=widget.file.path||file.metadataOnly||file.remoteOnly||file.bytes.isEmpty){
        throw StateError('Локальные данные недоступны');
      }
      if(file.bytes.length>_copyLimit){
        setState(()=>_size=file.bytes.length);
        throw StateError('Размер превышает 32 МБ');
      }
      final raw=widget.file.path.split('/').last;
      final cleaned=raw.replaceAll(RegExp(r'[<>:"/\\|?*\x00-\x1f]'),'_').trim().replaceAll(RegExp(r'^[. ]+|[. ]+$'),'');
      final name=cleaned.isEmpty?'vellum-file':cleaned;
      final saved=await (widget.saveCopy?.call(name,file.bytes)??FilePicker.platform.saveFile(
        dialogTitle:'Сохранить локальную копию',fileName:name,bytes:file.bytes));
      if(!mounted||!_current()||saved==null)return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Копия сохранена')));
    }catch(_){
      if(_current())setState(()=>_error='Не удалось сохранить копию. Исходный файл не изменён.');
    }finally{
      if(_current())setState((){_exporting=false;_copyInProgress=false;});
    }
  }

  Future<void> _preview()async{
    if(!_current()||!_previewAllowed||_reading||_exporting||_loadingMetadata)return;
    setState((){_reading=true;_error=null;_image=null;_text=null;_truncated=false;});
    try{
      final file=await ref.read(vaultControllerProvider).read(widget.file.path);
      if(!_current())return;
      if(file==null||file.remoteOnly||file.metadataOnly||file.path!=widget.file.path){
        throw StateError('Файл недоступен локально');
      }
      if(file.bytes.length>_limit!){
        setState(()=>_size=file.bytes.length);
        throw StateError('Файл слишком большой для встроенного просмотра');
      }
      if(_textTypes.contains(_extension)){
        final decoded=utf8.decode(file.bytes);
        setState((){
          _size=file.bytes.length;
          _truncated=decoded.length>_displayLimit;
          _text=_truncated?decoded.substring(0,_displayLimit):decoded;
        });
      }else{
        setState((){_size=file.bytes.length;_image=file.bytes;});
      }
    }on FormatException{
      if(_current())setState(()=>_error='Файл не является корректным текстом UTF-8');
    }on StateError catch(error){
      if(_current())setState(()=>_error=error.message.toString());
    }catch(_){
      if(_current())setState(()=>_error='Не удалось открыть локальный файл');
    }finally{
      if(_current())setState(()=>_reading=false);
    }
  }

  String _formatSize(int? size){
    if(size==null)return 'Неизвестен';
    if(size<1024)return '$size Б';
    if(size<1024*1024)return '${(size/1024).toStringAsFixed(1)} КБ';
    return '${(size/(1024*1024)).toStringAsFixed(1)} МБ';
  }

  @override
  Widget build(BuildContext context){
    ref.watch(vaultControllerProvider);
    if(!_current()){
      _image=null;_text=null;
      return Scaffold(appBar:AppBar(title:const Text('Сведения о файле')),
        body:const Center(child:Padding(padding:EdgeInsets.all(16),child:Text('Хранилище изменилось. Откройте файл заново.'))));
    }
    final limit=_limit;
    return Scaffold(
      appBar:AppBar(title:const Text('Сведения о файле')),
      body:ListView(padding:const EdgeInsets.all(16),children:[
        Text(widget.file.path.split('/').last,style:Theme.of(context).textTheme.headlineSmall),
        const SizedBox(height:8),
        Text(widget.file.path),
        const SizedBox(height:16),
        Text(widget.file.remoteOnly?'В облаке':'Локальная копия',style:Theme.of(context).textTheme.titleMedium),
        Text('Размер: ${_formatSize(_size)}'),
        Text('Изменён: ${widget.file.modifiedAt.toLocal().toIso8601String().replaceFirst('T',' ').split('.').first}'),
        const SizedBox(height:16),
        if(_loadingMetadata||_reading||_copyInProgress)const LinearProgressIndicator(),
        if(_error!=null)Text(_error!,style:TextStyle(color:Theme.of(context).colorScheme.error)),
        if(limit==null)const Text('Встроенный просмотр этого формата не поддерживается.'),
        if(limit!=null&&_size==null&&!_loadingMetadata)const Text('Размер неизвестен, предпросмотр недоступен.'),
        if(limit!=null&&_size!=null&&_size!>limit)Text('Лимит предпросмотра: ${_formatSize(limit)}.'),
        if(limit!=null&&!widget.file.remoteOnly)FilledButton(
          onPressed:_previewAllowed&&!_loadingMetadata&&!_reading&&!_exporting?_preview:null,child:const Text('Предпросмотр')),
        if(!widget.file.remoteOnly)OutlinedButton(onPressed:_copyAllowed&&!_loadingMetadata&&!_reading&&!_exporting?_exportCopy:null,
          child:const Text('Сохранить копию')),
        if(!widget.file.remoteOnly&&_size!=null&&_size!>_copyLimit)const Text('Лимит сохранения копии: 32 МБ.'),
        if(_text!=null)...[
          if(_truncated)const Text('Первые 20 000 символов'),
          Card(child:Padding(padding:const EdgeInsets.all(12),child:SelectionArea(child:Text(_text!)))),
        ],
        if(_image!=null)Image(image:ResizeImage(MemoryImage(_image!),width:1200,height:1200,policy:ResizeImagePolicy.fit),fit:BoxFit.contain,
          errorBuilder:(_,_,_)=>const Text('Не удалось декодировать изображение')),
      ]),
    );
  }
}
