import '../core/vault/life_hub.dart';
import '../core/markdown/task_checkbox_mapping.dart';
import '../core/vault/markdown_fences.dart';
import '../features/life_hub/collections_hub_screen.dart';
import '../features/life_hub/music_library_screen.dart';
import '../features/life_hub/label_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../app/providers.dart';
import '../core/vault/vault_models.dart';
import 'cached_vault_image.dart';

class ObsidianMarkdownView extends ConsumerWidget {
  const ObsidianMarkdownView({
    required this.source,
    this.notePath,
    this.onWikiLink,
    this.onToggleTask,
    super.key,
  });
  final String source;
  final String? notePath;
  final ValueChanged<String>? onWikiLink;
  final void Function(int index, bool checked)? onToggleTask;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final children = <Widget>[];
    var offset = 0;
    for (final match in markdownFences(
      source,
    ).where((fence) => fence.isDataview)) {
      if (match.start > offset) {
        children.add(
          _markdown(source.substring(offset, match.start), offset),
        );
      }
      children.add(
        _NativeDataviewBlock(
          source: match.body.trim(),
          notePath: notePath,
          onWikiLink: onWikiLink,
        ),
      );
      offset = match.end;
    }
    if (offset < source.length) {
      children.add(_markdown(source.substring(offset), offset));
    }
    return ListView(padding: const EdgeInsets.all(16), children: children);
  }

  Widget _markdown(String value, int blockStart) {
    final rendered = convertObsidianMarkdown(value);
    final count = onToggleTask == null ? 0 : renderedCheckboxStates(rendered).length;
    var ordinal = 0;
    return MarkdownBody(
    key: ValueKey((blockStart, value)),
    data: rendered,
    selectable: true,
    imageBuilder: (uri, title, alt) {
      final value = uri.scheme == 'vault-image'
          ? Uri.decodeComponent(uri.toString().substring('vault-image:'.length))
          : uri.toString();
      return ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 520),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(14),
          child: CachedVaultImage(
            source: value,
            notePath: notePath,
            fit: BoxFit.contain,
          ),
        ),
      );
    },
    onTapLink: (text, href, title) {
      if(href==null||href.isEmpty||href.startsWith('#'))return;
      try{
        if(href.startsWith('vault:')){
          onWikiLink?.call(Uri.decodeComponent(href.substring(6)));
          return;
        }
        final uri=Uri.tryParse(href);
        if(uri!=null&&!uri.hasScheme&&!uri.hasAuthority&&!uri.hasQuery){
          onWikiLink?.call(Uri.decodeComponent(href));
        }
      }on FormatException{ /* malformed local links are not navigation targets */ }
    },
    checkboxBuilder: (checked) {
      // The package may rebuild a MarkdownBody on theme changes; each complete
      // parse emits count checkboxes. Keep ordinal local to this source block.
      final index = count == 0 ? -1 : ordinal++ % count;
      return Checkbox(
        value: checked,
        onChanged: onToggleTask == null ? null : (next) {
          final desired = next ?? false;
          final marker = resolveRenderedCheckboxMarker(value, index, desired, convertObsidianMarkdown);
          onToggleTask!(marker == null ? -1 : blockStart + marker, desired);
        },
      );
    },
  );
  }
}

class _NativeDataviewBlock extends ConsumerWidget {
  const _NativeDataviewBlock({
    required this.source,
    required this.notePath,
    required this.onWikiLink,
  });

  final String source;
  final String? notePath;
  final ValueChanged<String>? onWikiLink;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final index = ref.watch(vaultControllerProvider).index;
    final current = notePath == null ? null : index.byPath(notePath!);
    final view = RegExp(
      r'''dv\.view\(["']([^"']+)["']''',
    ).firstMatch(source)?.group(1);
    // Native presentation of known, trusted vault schemas; never execute arbitrary JavaScript.
    if (source.contains('arachnid-card')) {
      final arachnids = lifeSections.firstWhere((s) => s.key == 'arachnids');
      return Card(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton.tonalIcon(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => LifeSectionScreen(section: arachnids),
                  ),
                ),
                icon: const Icon(Icons.bug_report_outlined),
                label: const Text('Паукообразные'),
              ),
              if (current != null && arachnids.includes(current)) ...[
                FilledButton.tonal(
                  onPressed: () =>
                      showCollectionAction(context, ref, arachnids, current),
                  child: const Text('Уход'),
                ),
                OutlinedButton.icon(
                  onPressed: () => showLabels(context, ref, [current]),
                  icon: const Icon(Icons.qr_code),
                  label: const Text('Бирка'),
                ),
              ],
            ],
          ),
        ),
      );
    }
    if (source.contains('collection-hub')) {
      final key = RegExp(
        r'section:\s*["\x27]([^"\x27]+)',
      ).firstMatch(source)?.group(1);
      final section = lifeSections.where((s) => s.key == key).firstOrNull;
      return Card(
        child: ListTile(
          leading: const Icon(Icons.dashboard_customize_outlined),
          title: Text(section?.title ?? 'Личные коллекции'),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) => section == null
                  ? const CollectionsHubScreen()
                  : LifeSectionScreen(section: section),
            ),
          ),
        ),
      );
    }
    if (source.contains('music-library')) {
      return Card(
        child: ListTile(
          leading: const Icon(Icons.music_note),
          title: const Text('Музыкальная библиотека'),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => Navigator.of(
            context,
          ).push(MaterialPageRoute(builder: (_) => const MusicLibraryScreen())),
        ),
      );
    }
    List<ParsedNote> notes = const [];
    String title;
    if (view?.endsWith('training-card') ?? false) {
      notes = current == null ? const [] : [current];
      title = 'Карточка тренировки';
    } else if (view?.endsWith('project-dashboard') ?? false) {
      final project =
          current?.frontmatter['project']?.toString() ?? current?.title;
      notes = index.notes
          .where((note) => note.frontmatter['project']?.toString() == project)
          .toList(growable: false);
      title = 'Проект';
    } else if (view?.endsWith('project-note-card') ?? false) {
      notes = current == null ? const [] : [current];
      title = 'Свойства заметки';
    } else if (view?.contains('reports/dashboard') ?? false) {
      notes = index.dailies;
      title = 'Данные отчёта';
    } else if (source.contains('dv.pages(')) {
      final token =
          RegExp(
            r'''dv\.pages\(["']([^"']*)["']''',
          ).firstMatch(source)?.group(1) ??
          '';
      notes = index.notes
          .where((note) {
            if (token.startsWith('#')) {
              return note.tags.contains(token.substring(1));
            }
            final folder = token.replaceAll('"', '');
            return folder.isEmpty || note.document.path.startsWith(folder);
          })
          .take(30)
          .toList(growable: false);
      title = source.contains('taskList') ? 'Задачи' : 'Результат Dataview';
    } else {
      return Card(
        color: Theme.of(context).colorScheme.errorContainer,
        child: ListTile(
          leading: const Icon(Icons.code_off),
          title: const Text('DataviewJS-выражение не поддерживается'),
          subtitle: SelectableText(source),
        ),
      );
    }
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 6),
            if (notes.isEmpty) const Text('Нет подходящих записей'),
            for (final note in notes.take(20))
              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                leading: Icon(
                  note.tasks.any((task) => !task.completed)
                      ? Icons.check_box_outline_blank
                      : Icons.description_outlined,
                ),
                title: Text(note.title),
                subtitle: note.frontmatter.isEmpty
                    ? null
                    : Text(
                        note.frontmatter.entries
                            .take(3)
                            .map((entry) => '${entry.key}: ${entry.value}')
                            .join(' · '),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                onTap: () => onWikiLink?.call(note.document.path),
              ),
          ],
        ),
      ),
    );
  }
}

String convertObsidianMarkdown(String value) {
  final result = StringBuffer();
  var offset = 0;
  for (final fence in markdownFences(value)) {
    result.write(_convertWikiLinks(value.substring(offset, fence.start)));
    if (fence.isDataview) {
      result.writeln(
        '> **Интерактивный блок Obsidian**  \n> В приложении его данные показаны в соответствующем нативном разделе.',
      );
    } else {
      result.write(value.substring(fence.start, fence.end));
    }
    offset = fence.end;
  }
  result.write(_convertWikiLinks(value.substring(offset)));
  return result.toString();
}

String _convertWikiLinks(
  String value,
) => value.replaceAllMapped(RegExp(r'(!)?\[\[([^\]|]+)(?:\|([^\]]+))?\]\]'), (
  match,
) {
  final target = match.group(2)!.trim();
  final label = match.group(3)?.trim() ?? target.split('/').last;
  final embedded = match.group(1) != null;
  final isImage = RegExp(
    r'\.(?:png|jpe?g|gif|webp|bmp|svg)$',
    caseSensitive: false,
  ).hasMatch(target);
  if (embedded && isImage) {
    return '![$label](vault-image:${Uri.encodeComponent(target)})';
  }
  return '[${embedded ? '📎 ' : ''}$label](vault:${Uri.encodeComponent(target)})';
});
