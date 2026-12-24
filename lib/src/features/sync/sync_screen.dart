import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/sync/sync_models.dart';
import '../../core/sync/conflict_review.dart';
import '../../shared/page_scaffold.dart';
import '../../shared/sync_diagnostic_copy.dart';
import '../../core/sync/sync_run_summary.dart';

class SyncScreen extends ConsumerWidget {
  const SyncScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final controller = ref.watch(syncControllerProvider);
    if (ref.watch(sessionControllerProvider).localWorkspaceActive) {
      return const PageScaffold(
        title: 'Синхронизация',
        subtitle: 'Офлайн-режим',
        child: Padding(
          padding: EdgeInsets.all(16),
          child: Card(
            child: ListTile(
              leading: Icon(Icons.folder_outlined),
              title: Text('Локальное хранилище'),
              subtitle: Text(
                'WebDAV отключён. Заметки остаются на устройстве. '
                'В настройках можно экспортировать ZIP или переключиться на отдельное облачное хранилище.',
              ),
            ),
          ),
        ),
      );
    }
    return PageScaffold(
      title: 'Синхронизация',
      subtitle: controller.activeProfile?.baseUrl.host,
      actions: [
        FilledButton.icon(
          onPressed: controller.busy ? null : controller.synchronize,
          icon: const Icon(Icons.sync),
          label: const Text('Синхронизировать'),
        ),
      ],
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 28),
        children: [
          Card(
            child: ListTile(
              leading: Icon(
                controller.conflicts.isEmpty
                    ? Icons.cloud_done_outlined
                    : Icons.sync_problem,
              ),
              title: Text(controller.syncMessage ?? 'Готово к синхронизации'),
              subtitle: Text(
                controller.error ??
                    'WebDAV-секреты защищены системным хранилищем',
              ),
            ),
          ),
          if(controller.recentSyncRuns.isNotEmpty)...[
            const SizedBox(height:12),
            _SyncRunHistory(runs:controller.recentSyncRuns,onClear:controller.busy||controller.fullSyncActive?null:()async{
              final profile=controller.activeProfile?.id;
              final confirmed=await showDialog<bool>(context:context,builder:(dialog)=>AlertDialog(
                title:const Text('Очистить диагностику?'),
                content:const Text('Будут удалены только локальные результаты попыток синхронизации, не заметки и не очередь.'),
                actions:[TextButton(onPressed:()=>Navigator.pop(dialog,false),child:const Text('Отмена')),
                  FilledButton(onPressed:()=>Navigator.pop(dialog,true),child:const Text('Очистить'))]));
              if(confirmed!=true||!context.mounted||controller.activeProfile?.id!=profile)return;
              try {await controller.clearRunHistory();}
              catch(_){if(context.mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Не удалось очистить диагностику')));}
            }),
          ],
          const SizedBox(height: 18),
          Row(
            children: [
              Expanded(
                child: Text(
                  'Локальные изменения',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
              if (controller.queue.any(
                (item) => item.state == SyncQueueState.error,
              ))
                TextButton.icon(
                  onPressed: controller.retryPending,
                  icon: const Icon(Icons.refresh),
                  label: const Text('Повторить'),
                ),
            ],
          ),
          const SizedBox(height: 8),
          if(controller.outboxQuarantineCount>0)Card(child:ListTile(
            leading:const Icon(Icons.warning_amber_outlined),
            title:Text('Повреждённые копии очереди: ${controller.outboxQuarantineCount}'),
            subtitle:const Text('Исходные данные сохранены зашифрованно в этом профиле. Они не отправляются в WebDAV.'),
          )),
          if(controller.queue.isEmpty)
            Card(child:ListTile(
              leading:const Icon(Icons.cloud_done_outlined),
              title:Text(controller.outboxQuarantineCount>0?'Нет распознанных необработанных изменений':'Необработанных изменений нет'),
            )),
          for (final item in controller.queue)
            Card(
              child: ListTile(
                leading: Icon(_queueIcon(item.state)),
                title: Text(
                  item.kind == SyncOperationKind.move
                      ? '${item.path} → ${item.destinationPath}'
                      : item.path,
                ),
                subtitle: Text(
                  '${_queueLabel(item.state)}${item.error == null ? '' : '\n${item.error}'}'
                  '${item.nextAutomaticRetryAt==null?'':'\nАвтоповтор не раньше ${TimeOfDay.fromDateTime(item.nextAutomaticRetryAt!.toLocal()).format(context)}'}',
                ),
                isThreeLine: item.error != null,
                trailing: item.state == SyncQueueState.error
                    ? IconButton(
                        tooltip: 'Повторить отправку',
                        onPressed: () => controller.retry(item.path),
                        icon: const Icon(Icons.refresh),
                      )
                    : null,
              ),
            ),
          const SizedBox(height: 18),
          Text('Конфликты', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 8),
          if (controller.conflicts.isEmpty)
            const Card(
              child: ListTile(
                leading: Icon(Icons.check_circle_outline),
                title: Text('Неразрешённых конфликтов нет'),
              ),
            ),
          for (final conflict in controller.conflicts)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(conflict.path, style: Theme.of(context).textTheme.titleMedium),
                    const Text('Файл изменён в приложении и на сервере'),
                    const SizedBox(height: 8),
                    Align(
                      alignment: AlignmentDirectional.centerEnd,
                      child: FilledButton.tonal(
                        onPressed: () => _resolve(context, ref, conflict),
                        child: const Text('Сравнить'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  static IconData _queueIcon(SyncQueueState state) => switch (state) {
    SyncQueueState.waiting => Icons.schedule,
    SyncQueueState.sending => Icons.cloud_upload_outlined,
    SyncQueueState.error => Icons.error_outline,
  };

  static String _queueLabel(SyncQueueState state) => switch (state) {
    SyncQueueState.waiting => 'Ожидает отправки',
    SyncQueueState.sending => 'Отправляется',
    SyncQueueState.error => 'Ошибка отправки',
  };

  Future<void> _resolve(
    BuildContext context,
    WidgetRef ref,
    SyncConflict conflict,
  ) async {
    final session = ref.read(sessionControllerProvider);
    final profileId = session.activeProfileId;
    final controller = ref.read(syncControllerProvider);
    final result = await showDialog<_Resolution>(
      context: context,
      builder: (context) => _ConflictDialog(conflict: conflict),
    );
    if (!context.mounted || result == null ||
        result.choice == ConflictResolution.deferred ||
        session.locked || session.activeProfileId != profileId ||
        !identical(ref.read(syncControllerProvider), controller)) {
      return;
    }
    await controller.resolveConflict(conflict, result.choice, merged: result.text);
  }
}

class _Resolution {
  const _Resolution(this.choice, [this.text]);
  final ConflictResolution choice;
  final String? text;
}

class _ConflictDialog extends StatefulWidget {
  const _ConflictDialog({required this.conflict});
  final SyncConflict conflict;

  @override
  State<_ConflictDialog> createState() => _ConflictDialogState();
}

class _ConflictDialogState extends State<_ConflictDialog> {
  late final ConflictReview review;
  late final TextEditingController editor;
  int selected = 0;

  @override
  void initState() {
    super.initState();
    review = inspectConflict(widget.conflict);
    editor = TextEditingController(text: review.suggestedText ?? review.localText);
  }

  @override
  void dispose() {
    editor.dispose();
    super.dispose();
  }

  void finish(ConflictResolution choice) => Navigator.pop(
    context,
    _Resolution(choice, choice == ConflictResolution.merged ? editor.text : null),
  );

  @override
  Widget build(BuildContext context) => AlertDialog(
    insetPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 16),
    scrollable: true,
    title: Text(widget.conflict.path),
    content: SizedBox(
      width: 720,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (widget.conflict.localMissing || widget.conflict.remoteMissing)
            Text(widget.conflict.remoteMissing
                ? 'Файл отсутствует на сервере. Принять удаление означает удалить локальную копию. Восстановление вернёт локальную версию на сервер.'
                : 'Локальная копия отсутствует. Принять удаление означает удалить серверную копию. Восстановление вернёт её локально.')
          else if (!review.textEditable)
            Text('Двоичный файл или текст неизвестной кодировки. '
                'Выберите целую версию без преобразования.\n'
                'Локальная: ${widget.conflict.local.length} байт\n'
                'Серверная: ${widget.conflict.remote.length} байт')
          else ...[
            const Text('Сравните версии и выберите, какую сохранить.'),
            if (review.suggestedText != null)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 8),
                child: Text('Объединены только новые строки исходного журнала. '
                    'Проверьте предложенный итог перед сохранением.'),
              ),
            Wrap(
              spacing: 6,
              runSpacing: 4,
              children: [
                for (final (index, label) in [
                  (0, 'Локальный текст'),
                  (1, 'Текст сервера'),
                  if (review.baseText != null) (2, 'Исходный текст'),
                ])
                  ChoiceChip(label: Text(label), selected: selected == index,
                    onSelected: (_) => setState(() => selected = index)),
              ],
            ),
            Container(
              constraints: const BoxConstraints(maxHeight: 140),
              decoration: BoxDecoration(border: Border.all(color: Theme.of(context).dividerColor),
                borderRadius: BorderRadius.circular(8)),
              padding: const EdgeInsets.all(8),
              child: SingleChildScrollView(
                child: SelectableText(switch (selected) {
                  1 => review.remoteText!,
                  2 => review.baseText!,
                  _ => review.localText!,
                }, style: const TextStyle(fontFamily: 'monospace', fontSize: 12)),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: editor,
              minLines: 3,
              maxLines: 6,
              style: const TextStyle(fontFamily: 'monospace'),
              decoration: const InputDecoration(labelText: 'Итоговая версия'),
            ),
          ],
        ],
      ),
    ),
    actions: [
      TextButton(onPressed: () => finish(ConflictResolution.deferred), child: const Text('Отложить')),
      TextButton(onPressed: () => finish(ConflictResolution.remote),
        child: Text(widget.conflict.remoteMissing ? 'Принять удаление' :
          widget.conflict.localMissing ? 'Восстановить локально' : 'Серверная')),
      TextButton(onPressed: () => finish(ConflictResolution.local),
        child: Text(widget.conflict.localMissing ? 'Принять удаление' :
          widget.conflict.remoteMissing ? 'Восстановить на сервере' : 'Локальная')),
      if (review.textEditable)
        FilledButton(onPressed: () => finish(ConflictResolution.merged), child: const Text('Сохранить итог')),
    ],
  );
}

class _SyncRunHistory extends StatelessWidget {
  const _SyncRunHistory({required this.runs,required this.onClear});
  final List<SyncRunSummary> runs;
  final VoidCallback? onClear;
  @override
  Widget build(BuildContext context)=>Card(child:ExpansionTile(
    leading:const Icon(Icons.monitor_heart_outlined),
    title:const Text('Диагностика попыток'),
    subtitle:Text('${runs.first.outcomeLabel} · ${(runs.first.elapsed.inMilliseconds/1000).toStringAsFixed(1)} сек. · на этом устройстве'),
    children:[
      for(final run in runs)
        Padding(padding:const EdgeInsets.fromLTRB(12,4,12,8),child:Column(
          crossAxisAlignment:CrossAxisAlignment.stretch,children:[
            SelectableText(run.safeText,style:Theme.of(context).textTheme.bodySmall),
            SyncDiagnosticCopy(summary:run),
            if(!identical(run,runs.last))const Divider(),
          ],
        )),
      TextButton.icon(onPressed:onClear,icon:const Icon(Icons.delete_outline),label:const Text('Очистить локальную диагностику')),
    ],
  ));
}
