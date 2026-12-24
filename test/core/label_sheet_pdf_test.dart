import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:pavel_vault/src/core/vault/label_sheet_pdf.dart';
import 'package:pavel_vault/src/core/vault/local_pdf_fonts.dart';
import 'package:pavel_vault/src/core/vault/life_hub.dart';
import 'package:pavel_vault/src/core/vault/vault_models.dart';
import 'package:qr/qr.dart';

void main() {
  test('A4 layout retains exact label dimensions and paginates without clipping', () {
    final slots=labelSlots(19);
    expect(slots,hasLength(19));
    expect(slots[0].page,0);
    expect(slots[17].page,0);
    expect(slots[18].page,1);
    expect(slots[0].leftMm,10);
    expect(slots[0].topMm,26);
    expect(slots[18].leftMm,10);
    expect(slots[18].topMm,26);
    for(final (index,slot) in slots.indexed) {
      expect(slot.leftMm+labelWidthMm,lessThanOrEqualTo(210));
      expect(slot.topMm+labelHeightMm,lessThanOrEqualTo(297));
      for(final other in slots.take(index).where((s)=>s.page==slot.page)) {
        final overlap=slot.leftMm<other.leftMm+labelWidthMm &&
          slot.leftMm+labelWidthMm>other.leftMm &&
          slot.topMm<other.topMm+labelHeightMm &&
          slot.topMm+labelHeightMm>other.topMm;
        expect(overlap,isFalse);
      }
    }
  });

  test('vector QR uses the exact Obsidian URI and four-module white quiet zone', () {
    final uri=lifeUri('pavel-vault','Areas/Растения/Monstera.md');
    final qr=QrImage(QrCode.fromData(data:uri,errorCorrectLevel:QrErrorCorrectLevel.M));
    final svg=labelQrSvg(uri);
    expect(svg,contains('viewBox="0 0 ${qr.moduleCount+8} ${qr.moduleCount+8}"'));
    var dark=0;
    for(var r=0;r<qr.moduleCount;r++) {
      for(var c=0;c<qr.moduleCount;c++) {
        if(qr.isDark(r,c)) dark++;
      }
    }
    expect(RegExp(r'fill="black"').allMatches(svg),hasLength(dark));
    expect(svg,contains('x="4" y="4"'));
    expect(()=>labelQrSvg('https://example.test/'),throwsA(isA<ArgumentError>()));
  });

  test('two-page PDF builds offline with local unicode fonts and no truncated page', () async {
    final fonts=await tryLocalPdfFonts();
    expect(fonts,isNotNull);
    final records=[
      for(var i=0;i<19;i++)
        if(i.isEven) LabelPrintRecord(id:'Растение $i',caption:'Monstera deliciosa',
          uri:lifeUri('pavel-vault','Areas/Растения/Растение $i.md'),specimen:false)
        else LabelPrintRecord(id:'LP-$i',caption:'Lasiodora parahybana',
          uri:lifeLabelUri('pavel-vault',ParsedNote(
            document:VaultDocument(path:'Areas/Паукообразные/Животные/Тестовый паук $i.md',
              bytes:Uint8List.fromList([35,32,65]),modifiedAt:DateTime(2026)),
            frontmatter:{'type':'specimen','id':'LP-$i'},body:'# A',
            type:VaultEntityType.note,tags:[],links:[],tasks:[],
          ),stableId:true),specimen:true),
    ];
    expect(records.where((r)=>Uri.parse(r.uri).queryParameters.containsKey('vellum_id')).length,9);
    final bytes=await buildLabelPdf(records,regular:fonts!.$1,bold:fonts.$2);
    expect(latin1.decode(bytes.sublist(0,5)),'%PDF-');
    expect(bytes.length,greaterThan(1000));
    expect(RegExp(r'/Type\s*/Page\b').allMatches(latin1.decode(bytes)),hasLength(2));
    final sample=Platform.environment['VELLUM_LABEL_PDF_SAMPLE'];
    if(sample!=null && sample.isNotEmpty) {
      await File(sample).writeAsBytes(bytes);
      await File('$sample.uris.json').writeAsString(jsonEncode(records.map((record)=>record.uri).toList()));
    }
  });
}
