import 'package:flutter/material.dart';

import '../core/sync/sync_models.dart';

class SyncProgressOverlay extends StatelessWidget {
  const SyncProgressOverlay({required this.progress,this.onStop,this.onMinimize,this.stopping=false,super.key});
  final SyncProgress progress;
  final VoidCallback? onStop;
  final VoidCallback? onMinimize;
  final bool stopping;

  @override
  Widget build(BuildContext context) => Stack(
    children: [
      const ModalBarrier(dismissible: false, color: Colors.black54),
      Center(
        child: Card(
          margin: const EdgeInsets.all(20),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.cloud_sync_outlined),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          'Обмен с WebDAV',
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 18),
                  LinearProgressIndicator(value: progress.total==0&&progress.completed==0?1:progress.fraction),
                  const SizedBox(height: 12),
                  Text(
                    progress.message,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  if (progress.counter != null) ...[
                    const SizedBox(height: 6),
                    Text(
                      progress.total==0&&progress.completed==0
                          ? '0 / 0 · Нет файлов'
                          : '${progress.counter}'
                            '${progress.fraction==null?'':' · ${(progress.fraction!*100).round()}%'}',
                      style: Theme.of(context).textTheme.labelLarge,
                      textAlign: TextAlign.end,
                    ),
                  ],
                  if(onStop!=null||stopping)...[
                    const SizedBox(height:12),
                    OutlinedButton.icon(onPressed:stopping?null:onStop,
                      icon:const Icon(Icons.stop_circle_outlined),
                      label:Text(stopping?'Остановка…':'Остановить после файла')),
                    Text('Текущий файл или пачка запросов завершатся; выполненное и очередь сохраняются.',
                      style:Theme.of(context).textTheme.bodySmall),
                  ],
                  if(onMinimize!=null) TextButton.icon(onPressed:onMinimize,icon:const Icon(Icons.unfold_less),label:const Text('Свернуть')),
                ],
              ),
            ),
          ),
        ),
      ),
    ],
  );
}
