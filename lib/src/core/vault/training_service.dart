import 'package:intl/intl.dart';

import '../../app/sync_controller.dart';
import '../../app/vault_controller.dart';
import '../crypto/encrypted_object_store.dart';
import 'vault_models.dart';

import 'training_definition.dart';
import 'vault_creation_support.dart';

final class TrainingService extends VaultCreationService {
  TrainingService(VaultController vault,this.sync):super(vault,sync.saveNote);
  final SyncController sync;

  Future<void> create({
    required DateTime date,
    required String sportKey,
    required Map<String, double?> metrics,
    String mood = 'good',
    String analysis = '',
    EncryptedObjectStore? expectedStore,
  }) async {
    if(!vault.ready)throw StateError('Хранилище не открыто');
    final store=expectedStore??vault.store;
    void requireWorkspace(){
      if(!vault.ready||!identical(vault.store,store))throw StateError('Хранилище было переключено');
    }
    requireWorkspace();
    if(!trainingDefinitions.any((item)=>item.key==sportKey))throw ArgumentError('Неизвестный вид тренировки');
    if(!['good','normal','tired','bad'].contains(mood))throw ArgumentError('Некорректное самочувствие');
    final sport = trainingDefinition(sportKey);
    for(final field in sport.metrics){
      final value=metrics[field.key];
      if((field.required&&(value==null||value<=0))||
          (value!=null&&(!value.isFinite||value<0||
          ((field.key=='avg_hr'||field.key=='max_hr')&&value==0)))){
        throw ArgumentError('Некорректное значение: ${field.label}');
      }
    }
    final dateValue = DateFormat('yyyy-MM-dd').format(date);
    final folder = 'Areas/Health/Traning/$dateValue';
    // The historical app formula is a rough estimate, not personalized
    // cardiovascular assessment or medical recovery guidance.
    final duration = metrics['duration']!;
    final heartRate = metrics['avg_hr'];
    double? trimp;
    int? load,recovery;
    if(heartRate!=null){
      final percent = heartRate / 190 * 100;
      final intensity = percent < 50 ? 0.3 : percent < 60 ? 0.5
          : percent < 70 ? 0.7 : percent < 80 ? 1.0 : percent < 90 ? 1.5 : 2.0;
      trimp = duration * intensity;
      load = ((trimp / 150) * 100).clamp(0,100).round();
      recovery = (((load / 25) * 24).round()).clamp(12,1 << 31);
    }
    final metricYaml = sport.metrics
        .map((field) => '  ${field.key}: ${metrics[field.key] ?? ''}')
        .join('\n');
    final source =
        '''---
created: $dateValue
date: $dateValue
time: "${DateFormat('HH:mm').format(date)}"
type: training-log
tags: [${sport.tags.join(', ')}]
sport:
  - ${sport.name}
sport_key: $sportKey
mood: $mood
metrics:
$metricYaml
assessment:
  trimp: ${trimp?.toStringAsFixed(1) ?? ''}
  load: ${load ?? ''}
  recovery_hours: ${recovery ?? ''}
  joint_risk: ${sport.jointRisk}
  cardio:
  source: ${heartRate == null ? 'not_estimated' : 'legacy_app_estimate'}
  hr_reference: ${heartRate == null ? '' : '190'}
---

# ${sport.icon} Тренировка — ${DateFormat('d MMMM yyyy', 'ru').format(date)} в ${DateFormat('HH:mm').format(date)}

```dataviewjs
await dv.view("Resources/Scripts/training-card");
```

## 📝 Анализ

${analysis.trim().isEmpty ? '> Заполнить после тренировки.' : analysis.trim()}

## 📌 Вывод

-
''';
    for(var index=1;index<=1000;index++){
      requireWorkspace();
      final path=index==1?'$folder/$sportKey.md':'$folder/$sportKey-$index.md';
      if(await vault.read(path)!=null)continue;
      requireWorkspace();
      try{
        await sync.saveNewNoteQueued(path,source,expectedStore:store);
        return;
      }on NoteRevisionChanged{
        // A newly created workout owns that filename.
      }
    }
    throw StateError('Не удалось подобрать свободное имя тренировки');
  }
}
