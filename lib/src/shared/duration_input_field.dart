import 'package:flutter/material.dart';

enum DurationValueUnit { hours, minutes }

class DurationInputField extends StatefulWidget {
  const DurationInputField({required this.controller,required this.label,required this.unit,
    this.required=false,this.enabled=true,super.key});
  final TextEditingController controller;
  final String label;
  final DurationValueUnit unit;
  final bool required,enabled;
  @override State<DurationInputField> createState()=>_DurationInputFieldState();
}

class _DurationInputFieldState extends State<DurationInputField>{
  late final TextEditingController _display;
  @override
  void initState(){
    super.initState();
    _display=TextEditingController(text:_format(widget.controller.text));
    widget.controller.addListener(_syncDisplay);
  }

  @override
  void didUpdateWidget(covariant DurationInputField oldWidget){
    super.didUpdateWidget(oldWidget);
    if(!identical(oldWidget.controller,widget.controller)){
      oldWidget.controller.removeListener(_syncDisplay);
      widget.controller.addListener(_syncDisplay);
    }
    _syncDisplay();
  }

  void _syncDisplay(){
    final text=_format(widget.controller.text);
    if(text!=_display.text)_display.text=text;
  }

  @override
  void dispose(){
    widget.controller.removeListener(_syncDisplay);
    _display.dispose();super.dispose();
  }

  @override
  Widget build(BuildContext context)=>TextFormField(
    controller:_display,enabled:widget.enabled,readOnly:true,onTap:widget.enabled?_pick:null,
    decoration:InputDecoration(labelText:widget.label,hintText:widget.unit==DurationValueUnit.hours?'Выберите часы и минуты':'Выберите минуты и секунды',
      suffixIcon:const Icon(Icons.timer_outlined)),
    validator:(_){
      final raw=widget.controller.text.trim();
      if(raw.isEmpty)return widget.required?'Укажите длительность':null;
      final value=double.tryParse(raw.replaceAll(',','.'));
      if(value==null||!value.isFinite||value<0||(widget.required&&value==0))return 'Укажите длительность';
      return null;
    },
  );

  Future<void> _pick()async{
    if(!widget.enabled)return;
    final original=widget.controller,unit=widget.unit;
    final result=await showDialog<(int,int)>(context:context,builder:(_)=>_DurationPickerDialog(
      label:widget.label,unit:unit,initial:_parts(original.text),hasValue:original.text.isNotEmpty));
    if(!mounted||result==null||!widget.enabled||!identical(original,widget.controller)||unit!=widget.unit)return;
    if(result.$1<0){original.clear();return;}
    original.text=_decimal(result.$1+result.$2/60);
  }

  (int,int) _parts(String source){
    final parsed=double.tryParse(source.replaceAll(',','.'));
    final value=parsed!=null&&parsed.isFinite&&parsed>=0?parsed:0.0;
    var major=value.floor();
    var minor=((value-major)*60).round();
    if(minor==60){major++;minor=0;}
    return(major,minor);
  }

  String _format(String source){
    if(source.trim().isEmpty)return '';
    final parts=_parts(source);
    return widget.unit==DurationValueUnit.hours?'${parts.$1} ч ${parts.$2} мин':'${parts.$1} мин ${parts.$2} сек';
  }

  String _decimal(double value)=>value.toStringAsFixed(6).replaceFirst(RegExp(r'\.?0+$'),'');
}

/// Route owns both controllers through the reverse animation.
class _DurationPickerDialog extends StatefulWidget{
  const _DurationPickerDialog({required this.label,required this.unit,required this.initial,required this.hasValue});
  final String label;
  final DurationValueUnit unit;
  final (int,int) initial;
  final bool hasValue;
  @override State<_DurationPickerDialog> createState()=>_DurationPickerDialogState();
}
class _DurationPickerDialogState extends State<_DurationPickerDialog>{
  final _form=GlobalKey<FormState>();
  late final _major=TextEditingController(text:widget.initial.$1.toString());
  late final _minor=TextEditingController(text:widget.initial.$2.toString());
  @override void dispose(){_major.dispose();_minor.dispose();super.dispose();}
  String? _whole(String? text,int max){
    final value=int.tryParse(text?.trim()??'');
    return value==null||value<0||value>max?'0–$max':null;
  }
  @override
  Widget build(BuildContext context)=>AlertDialog(insetPadding:const EdgeInsets.symmetric(horizontal:12,vertical:16),
    scrollable:true,title:Text(widget.label),content:Form(key:_form,child:_fields(context)),
    actions:[
      if(widget.hasValue)TextButton(onPressed:()=>Navigator.pop(context,(-1,0)),child:const Text('Очистить')),
      TextButton(onPressed:()=>Navigator.pop(context),child:const Text('Отмена')),
      FilledButton(onPressed:(){
        if(!_form.currentState!.validate())return;
        Navigator.pop(context,(int.parse(_major.text.trim()),int.parse(_minor.text.trim())));
      },child:const Text('Готово')),
    ],
  );
  Widget _fields(BuildContext context){
      final major=TextFormField(controller:_major,keyboardType:TextInputType.number,
        decoration:InputDecoration(labelText:widget.unit==DurationValueUnit.hours?'Часы':'Минуты'),
        validator:(value)=>_whole(value,999));
      final minor=TextFormField(controller:_minor,keyboardType:TextInputType.number,
        decoration:InputDecoration(labelText:widget.unit==DurationValueUnit.hours?'Минуты':'Секунды'),
        validator:(value)=>_whole(value,59));
      // AlertDialog measures intrinsic dimensions; LayoutBuilder in its
      // content throws on ordinary desktop widths. The screen width is
      // sufficient to choose the compact arrangement.
      return MediaQuery.sizeOf(context).width<380
        ? Column(mainAxisSize:MainAxisSize.min,children:[major,const SizedBox(height:10),minor])
        : Row(children:[Expanded(child:major),const SizedBox(width:12),Expanded(child:minor)]);
  }
}
