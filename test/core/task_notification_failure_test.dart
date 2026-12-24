import 'dart:io';
import 'dart:async';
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

class _OrderedNotifications implements TaskNotificationScheduler {
  final calls=<int>[];
  final first=Completer<void>(),release=Completer<void>();
  bool blocking=true;
  @override Future<void> initialize(void Function(String) onOpen)async{}
  @override Future<void> reconcile(Iterable<TaskDefinition> tasks)async{
    calls.add(tasks.length);
    if(blocking){blocking=false;first.complete();await release.future;}
  }
  @override void dispose(){}
}

void main(){
  test('disabling reminders serializes after reconciliation already in progress',()async{
    final root=await Directory.systemTemp.createTemp('vellum-notification-order-');
    final vault=VaultController();
    await vault.initializeStoreForTesting(EncryptedObjectStore(rootDirectory:root));
    final sync=SyncController(vault),notifications=_OrderedNotifications();
    final tasks=TaskController(vault,sync,notifications);
    addTearDown(()async{await sync.close();tasks.dispose();sync.dispose();vault.dispose();await root.delete(recursive:true);});
    final first=tasks.reconcileNotifications();
    await notifications.first.future;
    final disabled=tasks.configureNotifications(false);
    await Future<void>.delayed(Duration.zero);
    final callsBeforeRelease=List<int>.of(notifications.calls);
    notifications.release.complete();
    await Future.wait([first,disabled]);
    expect(callsBeforeRelease,hasLength(1));
    expect(notifications.calls,[0,0]);
    expect(tasks.notificationsEnabled,isFalse);
  });
  test('failed reminder toggle cannot block settings startup and leaves visible retry',()async{
    final vault=VaultController(),sync=SyncController(vault),notifications=_Notifications();
    final tasks=TaskController(vault,sync,notifications);
    addTearDown(()async{await sync.close();tasks.dispose();sync.dispose();vault.dispose();});
    await tasks.configureNotifications(false);
    expect(tasks.notificationsEnabled,isFalse);
    expect(tasks.notificationError,isNotNull);
    notifications.fail=false;
    await tasks.retryNotifications();
    expect(tasks.notificationError,isNull);
  });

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
