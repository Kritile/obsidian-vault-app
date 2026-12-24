import 'dart:typed_data';
import 'package:pdf/widgets.dart' as pw;

const labelsPerPage = 18;
const labelWidthMm = 60.0;
const labelHeightMm = 34.0;
const labelQrMm = 27.0;

class LabelPrintRecord {
  const LabelPrintRecord({required this.id,required this.caption,required this.uri,required this.specimen});
  final String id,caption,uri;
  final bool specimen;
}
class LabelSlot {
  const LabelSlot(this.page,this.leftMm,this.topMm);
  final int page;
  final double leftMm,topMm;
}
List<LabelSlot> labelSlots(int count)=>throw UnimplementedError();
String labelQrSvg(String uri)=>throw UnimplementedError();
Future<Uint8List> buildLabelPdf(List<LabelPrintRecord> records,{required pw.Font regular,required pw.Font bold}) async=>throw UnimplementedError();
