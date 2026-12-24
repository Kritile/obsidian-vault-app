import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/vault/life_hub.dart';
import '../../core/vault/vault_models.dart';
import '../../core/vault/reading_progress.dart';

class BookProgressDraft {
  const BookProgressDraft(this.currentPage, this.totalPages, this.comment);
  final int currentPage;
  final int? totalPages;
  final String comment;
}

class BookProgressEditor extends StatefulWidget {
  const BookProgressEditor({required this.note, this.latest, super.key});
  final ParsedNote note;
  final ReadingProgressRecord? latest;
  @override
  State<BookProgressEditor> createState() => _BookProgressEditorState();
}

class _BookProgressEditorState extends State<BookProgressEditor> {
  late final TextEditingController current;
  late final TextEditingController total;
  final comment = TextEditingController();
  String? error;

  @override
  void initState() {
    super.initState();
    current = TextEditingController(text: widget.latest?.currentPage.toString() ?? '');
    total = TextEditingController(text: widget.latest?.totalPages?.toString() ?? '');
  }

  @override
  void dispose() {
    current.dispose();
    total.dispose();
    comment.dispose();
    super.dispose();
  }

  void submit() {
    final page = int.tryParse(current.text.trim());
    final totalText = total.text.trim();
    final count = totalText.isEmpty ? null : int.tryParse(totalText);
    if (page == null || (totalText.isNotEmpty && count == null) ||
        !validReadingPages(page, count)) {
      setState(() => error = page != null && count != null && page > count
          ? 'Страница не может быть больше общего количества.'
          : 'Укажите корректные номера страниц; всего страниц можно не указывать.');
      return;
    }
    Navigator.pop(context, BookProgressDraft(page, count, comment.text.trim()));
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    insetPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 16),
    scrollable: true,
    title: const Text('Прогресс чтения'),
    content: SizedBox(width: 360, child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(lifeTitle(widget.note), style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 8),
        const Text('Запись попадёт в журнал; статус «Прочитал» автоматически не меняется.'),
        const SizedBox(height: 12),
        TextField(controller: current, keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          decoration: const InputDecoration(labelText: 'Текущая страница')),
        const SizedBox(height: 8),
        TextField(controller: total, keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          decoration: const InputDecoration(labelText: 'Всего страниц (необязательно)')),
        const SizedBox(height: 8),
        TextField(controller: comment, maxLines: 2,
          decoration: const InputDecoration(labelText: 'Комментарий')),
        if (error != null)
          Text(error!,style:TextStyle(color:Theme.of(context).colorScheme.error)),
      ],
    )),
    actions: [
      TextButton(onPressed: () => Navigator.pop(context), child: const Text('Отмена')),
      FilledButton(onPressed: submit, child: const Text('Записать прогресс')),
    ],
  );
}

Future<void> showBookProgress(BuildContext context, WidgetRef ref, ParsedNote note, ReadingProgressRecord? latest) async {
  final vault = ref.read(vaultControllerProvider);
  final session = ref.read(sessionControllerProvider);
  final sync = ref.read(syncControllerProvider);
  if (!vault.ready || session.locked || session.busy) return;
  final store = vault.store;
  final profileId = session.activeProfileId;
  bool current() => context.mounted && vault.ready && identical(vault.store, store) &&
    !session.locked && !session.busy && session.activeProfileId == profileId;
  final result = await showDialog<BookProgressDraft>(context: context,
    builder: (_) => BookProgressEditor(note: note, latest: latest));
  if (result == null || !current()) return;
  try {
    final target = await vault.read(note.document.path);
    if (!current()) return;
    final books = lifeSections.firstWhere((s)=>s.key=='books');
    if (target == null || !books.includes(vault.parser.parse(target))) {
      throw StateError('Карточка книги больше не существует');
    }
    final now = DateTime.now();
    final path = '$actionJournalFolder/${lifeDay(now)}-books-${lifeNewId(now)}.md';
    final existing = await vault.read(path);
    if (!current()) return;
    if (existing != null) throw StateError('Запись уже существует; повторите сохранение');
    final fields = <String,Object?>{
      'type':'vault-action','section':'books','target_path':note.document.path,
      'target_title':lifeTitle(note),'action':readingProgressAction,
      'day':lifeDay(now),'occurred_at':lifeLocalTime(now),'created':now.toUtc().toIso8601String(),
      'current_page':result.currentPage,'comment':result.comment,
    };
    if (result.totalPages != null) fields['total_pages'] = result.totalPages;
    await sync.saveNote(path, lifeMarkdown(fields,readingProgressAction,result.comment));
  } catch (error) {
    if (context.mounted) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text('Не удалось записать прогресс: $error')));
    }
  }
}
