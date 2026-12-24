import 'dart:io';
import 'dart:convert';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qr/qr.dart';
import '../../core/vault/label_sheet_pdf.dart';
import '../../core/vault/local_pdf_fonts.dart';
import '../../app/providers.dart';
import '../../core/vault/life_hub.dart';
import '../../core/vault/vault_models.dart';
import '../../core/vault/plant_identity_service.dart';

class _QrPainter extends CustomPainter {
  _QrPainter(this.data)
    : image = QrImage(
        QrCode.fromData(data: data, errorCorrectLevel: QrErrorCorrectLevel.M),
      );
  final String data;
  final QrImage image;
  @override
  void paint(Canvas canvas, Size size) {
    final side = size.shortestSide / (image.moduleCount + 8);
    final paint = Paint()..color = Colors.white;
    canvas.drawRect(Offset.zero & size, paint);
    paint.color = Colors.black;
    for (var r = 0; r < image.moduleCount; r++) {
      for (var c = 0; c < image.moduleCount; c++) {
        if (image.isDark(r, c)) {
          canvas.drawRect(
            Rect.fromLTWH(
              (c + 4) * side,
              (r + 4) * side,
              side + 0.1,
              side + 0.1,
            ),
            paint,
          );
        }
      }
    }
  }

  @override
  bool shouldRepaint(covariant _QrPainter oldDelegate) =>
      oldDelegate.data != data;
}

String _xml(String s) => const HtmlEscape(HtmlEscapeMode.element).convert(s);
String _labelId(ParsedNote n) => lifeText(n.frontmatter['id']).isEmpty
    ? lifeTitle(n)
    : lifeText(n.frontmatter['id']);
String _species(ParsedNote n) {
  final raw = lifeText(
    n.frontmatter['species'] ??
        n.frontmatter['Латинское название'] ??
        n.frontmatter['latin'],
  );
  return raw.replaceAll('[[', '').replaceAll(']]', '').split('|').first;
}

typedef _PlantLabelAssignment=Future<({List<ParsedNote> notes,int count,String? error})> Function(List<ParsedNote> notes);

typedef LabelPdfExport = Future<String?> Function(
  List<ParsedNote> notes, List<String> uris, bool Function() isCurrent,
);

Future<void> showLabels(
  BuildContext context,
  WidgetRef ref,
  List<ParsedNote> notes, {
  LabelPdfExport? pdfExport,
}) async {
  if (notes.isEmpty) return;
  final session = ref.read(sessionControllerProvider);
  final profile = session.activeProfile;
  final activeProfileId = session.activeProfileId;
  final vault = ref.read(vaultControllerProvider);
  final store = vault.ready ? vault.store : null;
  final segments = profile?.baseUrl.pathSegments.where((x) => x.isNotEmpty).toList();
  bool current() => context.mounted && !session.locked && !session.busy &&
    session.activeProfileId == activeProfileId &&
    (store == null ? !vault.ready : vault.ready && identical(vault.store, store));
  if (!current()) return;
  final service=PlantIdentityService(vault,ref.read(syncControllerProvider));
  bool unique(ParsedNote note){
    final identity=collectionLabelIdentity(note);
    if(identity==null)return false;
    final known=vault.ready?vault.index.notes:notes;
    final hits=known.where((n)=>collectionLabelIdentity(n)==identity).length;
    return hits==1;
  }
  Future<({List<ParsedNote> notes,int count,String? error})> assign(List<ParsedNote> selected)async{
    final result=List<ParsedNote>.of(selected);
    var count=0;
    for(var index=0;index<result.length;index++){
      final note=result[index];
      if(!_missingPlantId(note))continue;
      if(store==null||!current())return(notes:result,count:count,error:'Хранилище было переключено');
      try{
        await service.assign(note,expectedStore:store);
        if(!current())return(notes:result,count:count,error:'Хранилище было переключено');
        final updated=vault.index.byPath(note.document.path);
        if(updated==null)throw StateError('Карточка недоступна');
        result[index]=updated;count++;
      }catch(error){
        return(notes:result,count:count,error:'Не удалось назначить оставшиеся ID: $error');
      }
    }
    return(notes:result,count:count,error:null);
  }
  await showDialog<void>(
    context: context,
    builder: (_) => _LabelDialog(
      initialVault: segments?.isNotEmpty == true ? segments!.last : profile?.name ?? '',
      notes: List.unmodifiable(notes), isCurrent: current, unique:unique,
      assign:store==null?null:assign,
      pdfExport: pdfExport ?? exportLabelsPdf,
    ),
  );
}

bool _missingPlantId(ParsedNote note)=>lifeSections.firstWhere((s)=>s.key=='plants').includes(note)&&lifeText(note.frontmatter['id']).trim().isEmpty;

class _LabelDialog extends StatefulWidget {
  const _LabelDialog({required this.initialVault,required this.notes,
    required this.isCurrent,required this.pdfExport,required this.unique,this.assign});
  final String initialVault;
  final List<ParsedNote> notes;
  final bool Function() isCurrent;
  final bool Function(ParsedNote) unique;
  final _PlantLabelAssignment? assign;
  final LabelPdfExport pdfExport;
  @override
  State<_LabelDialog> createState() => _LabelDialogState();
}

class _LabelDialogState extends State<_LabelDialog> {
  late final TextEditingController controller;
  late List<ParsedNote> _notes;
  bool exporting = false, stableIds = false, assigning=false;
  String? _assignmentError;
  bool get busy=>exporting||assigning;
  @override
  void initState() {
    super.initState();
    controller = TextEditingController(text: widget.initialVault);
    _notes=List.of(widget.notes);
  }
  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  bool current() => mounted && widget.isCurrent();
  String _uri(String vault,ParsedNote note)=>lifeLabelUri(vault,note,stableId:stableIds&&widget.unique(note));
  Future<void> _assign()async{
    if(busy||widget.assign==null||!current())return;
    setState((){assigning=true;_assignmentError=null;});
    try{
      final result=await widget.assign!(_notes);
      if(!mounted)return;
      setState((){
        _notes=List.of(result.notes);_assignmentError=result.error;
        if(result.count>0)stableIds=true;
      });
    }catch(error){if(mounted)setState(()=>_assignmentError=error.toString());}
    finally{if(mounted)setState(()=>assigning=false);}
  }
  Future<void> export(bool pdf) async {
    final vault = controller.text.trim();
    if (busy || vault.isEmpty || !current()) return;
    final uris = _notes.map((note)=>_uri(vault,note)).toList(growable:false);
    setState(() => exporting = true);
    try {
      final count = pdf
          ? (await widget.pdfExport(_notes, uris, current) == null ? 0 : (_notes.length + labelsPerPage - 1) ~/ labelsPerPage)
          : (await exportLabelsSvg(_notes, uris, isCurrent: current)).length;
      if (mounted && current() && count > 0) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text('Сохранено листов: $count')));
      }
    } catch (error) {
      if (mounted && current()) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text('Не удалось сохранить бирки: $error')));
      }
    } finally {
      if (mounted) setState(() => exporting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final vault = controller.text.trim();
    final uri = vault.isEmpty ? '' : _uri(vault,_notes.first);
    final missing=_notes.where(_missingPlantId).length;
    final stableCount=_notes.where(widget.unique).length;
    _QrPainter? painter;
    if (uri.isNotEmpty) {
      try {
        if (utf8.encode(uri).length <= 1800) painter = _QrPainter(uri);
      } catch (_) {
        // The text field stays editable if the QR payload is too large.
      }
    }
    return PopScope(canPop:!assigning,child:AlertDialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 16),
      scrollable: true,
      title: Text(_notes.length == 1 ? 'QR · ${_labelId(_notes.first)}' : 'Бирки A4'),
      content: SizedBox(width: 340, child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(controller: controller, decoration: const InputDecoration(labelText: 'Имя Vault в Obsidian'),
            onChanged: (_) => setState(() {})),
          if (stableCount>0)
            SwitchListTile(
              contentPadding:EdgeInsets.zero,
              title:const Text('Устойчивый ID в Vellum'),
              subtitle:const Text('Vellum сможет найти карточку по уникальному ID после переименования. Для других сканеров используйте обычную метку.'),
              value:stableIds,
              onChanged:busy?null:(value)=>setState(()=>stableIds=value),
            ),
          if(missing>0&&widget.assign!=null)...[
            Text('$missing растений без ID. Можно один раз добавить уникальное свойство id в эти карточки; существующие ID не меняются.'),
            OutlinedButton.icon(onPressed:busy?null:_assign,icon:const Icon(Icons.tag),label:Text(assigning?'Назначение…':'Назначить ID ($missing)')),
          ],
          if(stableIds&&stableCount<_notes.length)Text('Устойчивые метки: $stableCount из ${_notes.length}; остальные используют путь.'),
          if(_assignmentError!=null)Text(_assignmentError!,style:TextStyle(color:Theme.of(context).colorScheme.error)),
          const SizedBox(height: 12),
          if (painter != null) AspectRatio(aspectRatio: 1, child: CustomPaint(painter: painter)),
          if (uri.isNotEmpty && painter == null) const Text('Слишком длинная ссылка для QR.'),
          const SizedBox(height: 8),
          Text(_notes.length == 1 ? lifeTitle(_notes.first) : '${_notes.length} бирок', textAlign: TextAlign.center),
          const Text('Бирки 60×34 мм. Печать A4 в масштабе 100%. Проверь открытие карточки на телефоне. Интернет не нужен.',textAlign: TextAlign.center),
          if (busy) const LinearProgressIndicator(),
        ],
      )),
      actions: [
        if (painter != null)
          TextButton(onPressed: busy ? null : () async {
            if (!current()) return;
            await Clipboard.setData(ClipboardData(text: uri));
            if (context.mounted && current()) ScaffoldMessenger.maybeOf(context)?.showSnackBar(const SnackBar(content: Text('Ссылка скопирована')));
          },child: const Text('Скопировать URI')),
        TextButton(onPressed: busy || painter == null ? null : () => export(false),child: const Text('SVG A4')),
        FilledButton(onPressed: busy || painter == null ? null : () => export(true),child: const Text('PDF A4')),
        TextButton(onPressed: assigning?null:()=>Navigator.pop(context),child: const Text('Закрыть')),
      ],
    ));
  }
}

Future<String?> exportLabelsPdf(List<ParsedNote> notes, List<String> uris, bool Function() isCurrent) async {
  if (notes.length != uris.length || notes.isEmpty) throw ArgumentError('Некорректный список бирок');
  if (!isCurrent()) return null;
  final fonts = await tryLocalPdfFonts();
  if (fonts == null) throw StateError('Не найден локальный Unicode-шрифт. Используйте SVG A4.');
  final records = [
    for (var index=0; index<notes.length; index++)
      LabelPrintRecord(id:_labelId(notes[index]),
        caption:_species(notes[index]).isEmpty ? lifeTitle(notes[index]) : _species(notes[index]),
        uri:uris[index], specimen:notes[index].frontmatter['type']=='specimen'),
  ];
  final bytes = await buildLabelPdf(records,regular:fonts.$1,bold:fonts.$2);
  if (!isCurrent()) return null;
  return FilePicker.platform.saveFile(dialogTitle:'Сохранить бирки PDF A4',
    fileName:'vellum-labels.pdf',type:FileType.custom,allowedExtensions:const ['pdf'],bytes:bytes);
}

Future<List<String>> exportLabelsSvg(
  List<ParsedNote> notes,
  List<String> uris, {
  bool Function()? isCurrent,
}) async {
  if (notes.length != uris.length || notes.isEmpty) throw ArgumentError('Некорректный список бирок');
  if (isCurrent?.call() == false) return [];
  // Validate every QR before requesting a destination or writing a partial sheet.
  for (final uri in uris) { labelQrSvg(uri); }
  final dir = await FilePicker.platform.getDirectoryPath(
    dialogTitle: 'Папка для бирок SVG',
  );
  if (dir == null || isCurrent?.call() == false) return [];
  final result = <String>[];
  for (var start = 0; start < notes.length; start += labelsPerPage) {
    if (isCurrent?.call() == false) break;
    final b = StringBuffer(
      '<svg xmlns="http://www.w3.org/2000/svg" width="210mm" height="297mm" viewBox="0 0 210 297"><rect width="210" height="297" fill="white"/><text x="10" y="12" font-family="sans-serif" font-size="5" font-weight="bold">Бирки Vellum — печать 100%</text>',
    );
    for (var i = start; i < notes.length && i < start + labelsPerPage; i++) {
      final n = notes[i],
          j = i - start,
          x = 10 + (j % 3) * 65,
          y = 26 + (j ~/ 3) * 40;
      final image = QrImage(
        QrCode.fromData(
          data: uris[i],
          errorCorrectLevel: QrErrorCorrectLevel.M,
        ),
      );
      final s = 27 / (image.moduleCount + 8);
      b.write(
        '<g transform="translate($x $y)"><rect x=".1" y=".1" width="59.8" height="33.8" fill="white" stroke="#333" stroke-width=".2"/>',
      );
      for (var r = 0; r < image.moduleCount; r++) {
        for (var c = 0; c < image.moduleCount; c++) {
          if (image.isDark(r, c)) {
            b.write(
              '<rect x="${1.5 + (c + 4) * s}" y="${3.5 + (r + 4) * s}" width="$s" height="$s" fill="black"/>',
            );
          }
        }
      }
      final id = _labelId(n),
          sp = _species(n),
          shirt = sp.isEmpty ? lifeTitle(n) : sp;
      b.write(
        '<text x="30" y="8" font-family="sans-serif" font-weight="bold" font-size="${id.length > 13 ? 3 : 4.4}">${_xml(id)}</text><text x="30" y="15" font-family="sans-serif" font-size="2.4" textLength="27" lengthAdjust="spacingAndGlyphs">${_xml(shirt)}</text><text x="30" y="27" font-family="sans-serif" font-size="2.3">${n.frontmatter['type'] == 'specimen' ? 'Не брать руками' : 'Карточка растения'}</text></g>',
      );
    }
    b.write('</svg>');
    final file = File(
      '$dir/vellum-labels-${DateTime.now().microsecondsSinceEpoch}-${start ~/ labelsPerPage + 1}.svg',
    );
    await file.writeAsString(b.toString(), flush: true);
    result.add(file.path);
  }
  return result;
}
