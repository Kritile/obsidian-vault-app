import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../app/providers.dart';
import '../../core/vault/workspace_navigation.dart';
import '../vault/note_screen.dart';
import '../sync/sync_screen.dart';

class VaultDiagnosticsScreen extends ConsumerStatefulWidget {
  const VaultDiagnosticsScreen({super.key});
  @override
  ConsumerState<VaultDiagnosticsScreen> createState() => _VaultDiagnosticsScreenState();
}

class _VaultDiagnosticsScreenState extends ConsumerState<VaultDiagnosticsScreen> {
  WorkspaceIssueKind? _kind;
  String _query = '';
  Object? _documentSnapshot;
  WorkspaceDiagnostics? _diagnostics;

  String _name(WorkspaceIssueKind kind) => switch (kind) {
    WorkspaceIssueKind.missingLink => 'Не найдена ссылка',
    WorkspaceIssueKind.ambiguousLink => 'Неоднозначная ссылка',
    WorkspaceIssueKind.duplicateName => 'Повторяющееся имя',
  };

  @override
  Widget build(BuildContext context) {
    final vault = ref.watch(vaultControllerProvider);
    final sync = ref.watch(syncControllerProvider);
    final session = ref.watch(sessionControllerProvider);
    if (!vault.ready || session.locked) {
      return Scaffold(appBar: AppBar(title: const Text('Диагностика Vault')),
        body: const Center(child: Text('Откройте хранилище')));
    }
    if (!identical(_documentSnapshot, vault.documents) || _diagnostics == null) {
      _documentSnapshot = vault.documents;
      _diagnostics = WorkspaceNavigation(vault.index.notes, vault.index.documents).diagnostics();
    }
    final health = _diagnostics!;
    final selected = health.issues.where((e) =>
      (_kind == null || e.kind == _kind) &&
      '${e.sourcePath} ${e.target}'.toLowerCase().contains(_query.toLowerCase()))
      .toList(growable: false);
    final time = session.activeProfile?.lastSyncAt;
    final metrics = <(String, String, IconData)>[
      ('Заметки', '${health.notes}', Icons.description_outlined),
      ('Вложения офлайн', '${health.localAttachments}', Icons.download_done),
      ('Только в облаке', '${health.remoteAttachments}', Icons.cloud_outlined),
      ('Очередь', '${sync.queue.length}', Icons.schedule),
      ('Конфликты', '${sync.conflicts.length}', Icons.warning_amber_outlined),
      ('Замечания', '${health.totalIssues}', Icons.link_off),
    ];
    return Scaffold(
      appBar: AppBar(title: const Text('Диагностика Vault')),
      body: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(sync.busy ? 'Выполняется синхронизация' : 'Состояние локального индекса',
                  style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 6),
                Text(time == null ? 'Последняя синхронизация неизвестна'
                  : 'Последняя синхронизация: ${DateFormat('dd.MM.yyyy HH:mm').format(time.toLocal())}'),
                const SizedBox(height: 8),
                const Text('Только чтение. Отложенные вложения считаются известными файлами. '
                  'Отсутствующая ссылка означает, что цель не найдена в текущем индексе, а не обязательно на сервере.'),
                TextButton.icon(icon: const Icon(Icons.sync),
                  label: const Text('Открыть синхронизацию'),
                  onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
                    builder: (_) => const SyncScreen()))),
              ]),
            ),
          ),
          LayoutBuilder(builder: (context, constraints) {
            final width = constraints.maxWidth;
            final columns = width >= 800 ? 3 : width >= 320 ? 2 : 1;
            return Wrap(spacing: 8, runSpacing: 8, children: [
              for (final metric in metrics) SizedBox(
                width: (width - (columns - 1) * 8) / columns,
                child: Card(child: Padding(padding: const EdgeInsets.all(12),
                  child: Row(children: [
                    Icon(metric.$3, color: Theme.of(context).colorScheme.primary),
                    const SizedBox(width: 8),
                    Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(metric.$2, style: Theme.of(context).textTheme.headlineSmall),
                      Text(metric.$1),
                    ])),
                  ]))),
              ),
            ]);
          }),
          const SizedBox(height: 16),
          Text('Проверка ссылок', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 8),
          TextField(onChanged: (v) => setState(() => _query = v),
            decoration: const InputDecoration(prefixIcon: Icon(Icons.search),
              labelText: 'Найти замечание', border: OutlineInputBorder())),
          const SizedBox(height: 8),
          Wrap(spacing: 6, runSpacing: 6, children: [
            ChoiceChip(label: const Text('Все'), selected: _kind == null,
              onSelected: (_) => setState(() => _kind = null)),
            for (final kind in WorkspaceIssueKind.values)
              ChoiceChip(label: Text(_name(kind)), selected: _kind == kind,
                onSelected: (_) => setState(() => _kind = kind)),
          ]),
          const SizedBox(height: 8),
          if (health.totalIssues > health.issues.length)
            Text('Показаны первые ${health.issues.length} из ${health.totalIssues} замечаний.'),
          if (selected.isEmpty)
            const Card(child: Padding(padding: EdgeInsets.all(16),
              child: Text('Нет замечаний по выбранному фильтру.'))),
          for (final item in selected.take(150))
            Card(child: ListTile(
              leading: Icon(item.kind == WorkspaceIssueKind.missingLink
                ? Icons.link_off : Icons.alt_route),
              title: Text(item.target, maxLines: 2, overflow: TextOverflow.ellipsis),
              subtitle: Text('${_name(item.kind)}\n${item.sourcePath}',
                maxLines: 3, overflow: TextOverflow.ellipsis),
              onTap: () {
                final current = ref.read(vaultControllerProvider).index.byPath(item.sourcePath);
                if (current != null && !ref.read(sessionControllerProvider).locked) {
                  Navigator.of(context).push(MaterialPageRoute<void>(
                    builder: (_) => NoteScreen(note: current)));
                }
              },
            )),
          if (selected.length > 150)
            const Padding(padding: EdgeInsets.all(8),
              child: Text('Уточните поиск, чтобы увидеть остальные замечания.')),
          const SizedBox(height: 24),
        ],
      ),
    );
  }
}
