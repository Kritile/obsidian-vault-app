import 'dart:io';
import 'dart:convert';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qr/qr.dart';
import '../../app/providers.dart';
import '../../core/vault/life_hub.dart';
import '../../core/vault/vault_models.dart';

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

String _uri(WidgetRef ref, String vault, ParsedNote n) {
  final basename = n.document.path.split('/').last;
  final docs = ref.read(vaultControllerProvider).index.documents;
  final count = docs.where((d) => d.path.split('/').last == basename).length;
  return lifeUri(vault, count > 1 ? n.document.path : basename);
}

typedef LabelPdfExport = Future<String?> Function(List<ParsedNote> notes,List<String> uris,bool Function() isCurrent);

Future<void> showLabels(
  BuildContext context,
  WidgetRef ref,
  List<ParsedNote> notes, {
  LabelPdfExport? pdfExport,
}) async {
  if (notes.isEmpty) return;
  final profile = ref.read(sessionControllerProvider).activeProfile;
  final segments = profile?.baseUrl.pathSegments
      .where((x) => x.isNotEmpty)
      .toList();
  final controller = TextEditingController(
    text: segments?.isNotEmpty == true ? segments!.last : profile?.name ?? '',
  );
  try {
    await showDialog<void>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setState) {
          final vault = controller.text.trim();
          final uri = vault.isEmpty ? '' : _uri(ref, vault, notes.first);
          return AlertDialog(
            title: Text(
              notes.length == 1 ? 'QR · ${_labelId(notes.first)}' : 'Бирки A4',
            ),
            content: SizedBox(
              width: 340,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextField(
                      controller: controller,
                      decoration: const InputDecoration(
                        labelText: 'Имя Vault в Obsidian',
                      ),
                      onChanged: (_) => setState(() {}),
                    ),
                    const SizedBox(height: 12),
                    if (uri.isNotEmpty)
                      AspectRatio(
                        aspectRatio: 1,
                        child: CustomPaint(painter: _QrPainter(uri)),
                      ),
                    const SizedBox(height: 8),
                    Text(
                      notes.length == 1
                          ? lifeTitle(notes.first)
                          : '${notes.length} бирок',
                      textAlign: TextAlign.center,
                    ),
                    const Text(
                      'Проверь открытие карточки на телефоне. Интернет не нужен.',
                      textAlign: TextAlign.center,
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              if (uri.isNotEmpty)
                TextButton(
                  onPressed: () async {
                    await Clipboard.setData(ClipboardData(text: uri));
                    if (context.mounted) {
                      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
                        const SnackBar(content: Text('Ссылка скопирована')),
                      );
                    }
                  },
                  child: const Text('Скопировать URI'),
                ),
              FilledButton(
                onPressed: vault.isEmpty
                    ? null
                    : () async {
                        final paths = await exportLabelsSvg(
                          notes,
                          notes.map((n) => _uri(ref, vault, n)).toList(),
                        );
                        if (context.mounted && paths.isNotEmpty) {
                          ScaffoldMessenger.maybeOf(context)?.showSnackBar(
                            SnackBar(
                              content: Text(
                                'Сохранено листов: ${paths.length}',
                              ),
                            ),
                          );
                        }
                      },
                child: const Text('Экспорт A4'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Закрыть'),
              ),
            ],
          );
        },
      ),
    );
  } finally {
    controller.dispose();
  }
}

Future<List<String>> exportLabelsSvg(
  List<ParsedNote> notes,
  List<String> uris,
) async {
  final dir = await FilePicker.platform.getDirectoryPath(
    dialogTitle: 'Папка для бирок SVG',
  );
  if (dir == null) return [];
  final result = <String>[];
  for (var start = 0; start < notes.length; start += 18) {
    final b = StringBuffer(
      '<svg xmlns="http://www.w3.org/2000/svg" width="210mm" height="297mm" viewBox="0 0 210 297"><rect width="210" height="297" fill="white"/><text x="10" y="12" font-family="sans-serif" font-size="5" font-weight="bold">Бирки Vellum — печать 100%</text>',
    );
    for (var i = start; i < notes.length && i < start + 18; i++) {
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
      '$dir/vellum-labels-${DateTime.now().microsecondsSinceEpoch}-${start ~/ 18 + 1}.svg',
    );
    await file.writeAsString(b.toString(), flush: true);
    result.add(file.path);
  }
  return result;
}
