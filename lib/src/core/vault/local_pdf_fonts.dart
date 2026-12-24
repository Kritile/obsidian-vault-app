import 'dart:io';
import 'package:pdf/widgets.dart' as pw;

/// Use locally installed fonts only; no online fonts or dependent services.
Future<(pw.Font,pw.Font)?> tryLocalPdfFonts() async {
  final windows = Platform.environment['WINDIR'];
  final regularPaths = [
    '/system/fonts/Roboto-Regular.ttf',
    '/system/fonts/RobotoStatic-Regular.ttf',
    '/system/fonts/NotoSans-Regular.ttf',
    '/system/fonts/NotoSansDisplay-Regular.ttf',
    '/usr/share/fonts/TTF/DejaVuSans.ttf',
    '/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf',
    '/usr/share/fonts/truetype/noto/NotoSans-Regular.ttf',
    '/System/Library/Fonts/Supplemental/Arial.ttf',
    if (windows != null) '$windows/Fonts/arial.ttf',
    if (windows != null) '$windows/Fonts/segoeui.ttf',
  ];
  final boldPaths = [
    '/system/fonts/Roboto-Bold.ttf',
    '/system/fonts/RobotoStatic-Bold.ttf',
    '/system/fonts/NotoSans-Bold.ttf',
    '/usr/share/fonts/TTF/DejaVuSans-Bold.ttf',
    '/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf',
    '/usr/share/fonts/truetype/noto/NotoSans-Bold.ttf',
    '/System/Library/Fonts/Supplemental/Arial Bold.ttf',
    if (windows != null) '$windows/Fonts/arialbd.ttf',
    if (windows != null) '$windows/Fonts/segoeuib.ttf',
  ];
  final regular = await _firstFont(regularPaths);
  if (regular == null) return null;
  final bold = await _firstFont(boldPaths);
  return (regular, bold ?? regular);
}

Future<pw.Font?> _firstFont(List<String> paths) async {
  for (final path in paths) {
    try {
      final file = File(path);
      if (!await file.exists()) continue;
      final bytes = await file.readAsBytes();
      return pw.Font.ttf(bytes.buffer.asByteData(bytes.offsetInBytes, bytes.lengthInBytes));
    } catch (_) {
      // A broken/inaccessible local font should not prevent trying the next.
    }
  }
  return null;
}
