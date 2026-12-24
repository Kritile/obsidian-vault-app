import 'dart:convert';
import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:qr/qr.dart';

const labelsPerPage = 18;
const labelWidthMm = 60.0;
const labelHeightMm = 34.0;
const labelQrMm = 27.0;

class LabelPrintRecord {
  const LabelPrintRecord({
    required this.id,
    required this.caption,
    required this.uri,
    required this.specimen,
  });
  final String id, caption, uri;
  final bool specimen;
}

class LabelSlot {
  const LabelSlot(this.page, this.leftMm, this.topMm);
  final int page;
  final double leftMm, topMm;
}

List<LabelSlot> labelSlots(int count) {
  if (count < 0 || count > 1000) throw ArgumentError.value(count, 'count');
  return [
    for (var index = 0; index < count; index++)
      LabelSlot(index ~/ labelsPerPage,
        10.0 + (index % labelsPerPage % 3) * 65,
        26.0 + (index % labelsPerPage ~/ 3) * 40),
  ];
}

/// QR-only vector with the exact input payload and four-module quiet zone.
String labelQrSvg(String uri) {
  final parsed = Uri.tryParse(uri);
  if (parsed?.scheme != 'obsidian' || parsed?.host != 'open' ||
      (parsed?.queryParameters['vault'] ?? '').isEmpty ||
      (parsed?.queryParameters['file'] ?? '').isEmpty ||
      utf8.encode(uri).length > 1800) {
    throw ArgumentError('Некорректная или слишком длинная ссылка Obsidian');
  }
  final qr = QrImage(QrCode.fromData(data: uri, errorCorrectLevel: QrErrorCorrectLevel.M));
  final side = qr.moduleCount + 8;
  final svg = StringBuffer('<svg xmlns="http://www.w3.org/2000/svg" '
      'viewBox="0 0 $side $side"><rect width="$side" height="$side" fill="white"/>');
  for (var row = 0; row < qr.moduleCount; row++) {
    for (var column = 0; column < qr.moduleCount; column++) {
      if (qr.isDark(row, column)) {
        svg.write('<rect x="${column + 4}" y="${row + 4}" width="1" height="1" fill="black"/>');
      }
    }
  }
  svg.write('</svg>');
  return svg.toString();
}

String _short(String text, int limit) {
  final clean = text.replaceAll(RegExp(r'[\r\n\t]+'), ' ').trim();
  final units = clean.runes.toList();
  return units.length <= limit ? clean : '${String.fromCharCodes(units.take(limit - 1))}…';
}

pw.Widget _fitText(String text, pw.Font font, double millimeterSize, double heightMm) =>
  pw.SizedBox(width: 28 * PdfPageFormat.mm, height: heightMm * PdfPageFormat.mm,
    child: pw.FittedBox(fit: pw.BoxFit.scaleDown, alignment: pw.Alignment.centerLeft,
      child: pw.Text(text, style: pw.TextStyle(font: font, fontSize: millimeterSize * PdfPageFormat.mm))));

Future<Uint8List> buildLabelPdf(List<LabelPrintRecord> records, {
  required pw.Font regular, required pw.Font bold,
}) async {
  if (records.isEmpty) throw ArgumentError('Нет бирок для печати');
  final slots = labelSlots(records.length);
  // Construct all QR vectors first: malformed URI never creates a partial PDF.
  final vectors = records.map((record) => labelQrSvg(record.uri)).toList(growable: false);
  const mm = PdfPageFormat.mm;
  final pdf = pw.Document(title: 'Vellum labels A4', author: 'Vellum');
  final pageCount = (records.length + labelsPerPage - 1) ~/ labelsPerPage;
  for (var page = 0; page < pageCount; page++) {
    final start = page * labelsPerPage;
    final end = (start + labelsPerPage).clamp(0, records.length).toInt();
    pdf.addPage(pw.Page(
      pageFormat: PdfPageFormat.a4,
      margin: pw.EdgeInsets.zero,
      build: (_) => pw.SizedBox(
        width: PdfPageFormat.a4.width,
        height: PdfPageFormat.a4.height,
        child: pw.Stack(children: [
          pw.Positioned(left: 10 * mm, top: 8 * mm,
            child: pw.Text('Бирки Vellum — печать 100% · ${page + 1}/$pageCount',
              style: pw.TextStyle(font: bold, fontSize: 4.5 * mm))),
          for (var index = start; index < end; index++)
            pw.Positioned(
              left: slots[index].leftMm * mm, top: slots[index].topMm * mm,
              child: pw.Container(
                width: labelWidthMm * mm, height: labelHeightMm * mm,
                decoration: pw.BoxDecoration(
                  color: PdfColors.white,
                  border: pw.Border.all(color: PdfColors.grey800, width: .2 * mm),
                ),
                child: pw.Stack(children: [
                  pw.Positioned(left: 1.5 * mm, top: 3.5 * mm,
                    child: pw.SvgImage(svg: vectors[index], width: labelQrMm * mm, height: labelQrMm * mm)),
                  pw.Positioned(left: 30 * mm, top: 3 * mm,
                    child: _fitText(_short(records[index].id, 40), bold, 4.4, 8)),
                  pw.Positioned(left: 30 * mm, top: 12 * mm,
                    child: _fitText(_short(records[index].caption, 65), regular, 2.8, 8)),
                  pw.Positioned(left: 30 * mm, top: 25 * mm,
                    child: _fitText(records[index].specimen ? 'Не брать руками' : 'Карточка растения',
                      regular, 2.3, 5)),
                ]),
              ),
            ),
        ]),
      ),
    ));
  }
  return pdf.save();
}
