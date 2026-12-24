import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:pavel_vault/src/app/sync_controller.dart';
import 'package:pavel_vault/src/app/task_controller.dart';
import 'package:pavel_vault/src/app/vault_controller.dart';
import 'package:pavel_vault/src/core/crypto/encrypted_object_store.dart';
import 'package:pavel_vault/src/core/tasks/task_models.dart';
import 'package:pavel_vault/src/core/tasks/task_notification_service.dart';

class _Notifications implements TaskNotificationScheduler {
  bool fail=true,failInitialize=false;
  @override Future<void> initialize(void Function(String) onOpen)async{if(failInitialize)throw StateError('Initialization failed');}
  @override Future<void> reconcile(Iterable<TaskDefinition> tasks)async{
    if(fail)throw StateError('Notification service unavailable');
  }
  @override void dispose(){}
}

void main(){
  test('failed notification initialization is visible and retryable without blocking startup',()async{
    final vault=VaultController(),sync=SyncController(vault),notifications=_Notifications()..failInitialize=true..fail=false;
    final tasks=TaskController(vault,sync,notifications);
    addTearDown(()async{await sync.close();tasks.dispose();sync.dispose();vault.dispose();});
    await tasks.initializeNotifications();
    expect(tasks.notificationError,isNotNull);
    notifications.failInitialize=false;
    await tasks.retryNotifications();
    expect(tasks.notificationError,isNull);
  });

  test('saved task creation and completion succeed when system reminder reconciliation fails',()async{
    final root=await Directory.systemTemp.createTemp('vellum-notification-failure-');
    final vault=VaultController();
    await vault.initializeStoreForTesting(EncryptedObjectStore(rootDirectory:root));
    final sync=SyncController(vault),notifications=_Notifications();
    final tasks=TaskController(vault,sync,notifications);
    addTearDown(()async{await sync.close();tasks.dispose();sync.dispose();vault.dispose();await root.delete(recursive:true);});
    final path=await tasks.create(title:'Exactly one task',remindAt:DateTime.now().add(const Duration(days:1)));
    expect(path,'Tasks/Exactly one task.md');
    expect(tasks.tasks,hasLength(1));
    expect(tasks.notificationError,isNotNull);
    expect((await vault.read(path))!.text,contains('Exactly one task'));
    await tasks.setComplete(tasks.tasks.single,true);
    expect(tasks.tasks.single.completed,isTrue);
    expect(tasks.tasks,hasLength(1));
    notifications.fail=false;
    await tasks.retryNotifications();
    expect(tasks.notificationError,isNull);
    expect(tasks.tasks,hasLength(1));
  });
}
