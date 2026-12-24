import 'dart:convert';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';

import '../../app/sync_controller.dart';
import '../../app/task_controller.dart';
import '../../app/vault_controller.dart';
import '../crypto/encrypted_object_store.dart';
import '../tasks/task_models.dart';
import '../vault/daily_note_service.dart';
import '../vault/life_hub.dart';
import '../vault/vault_models.dart';
import 'watch_bridge_server.dart';
import 'watch_protocol.dart';

const _tokenKey = '__vellum_watch_token_v1__';
const _pairedDeviceKey = '__vellum_watch_pair_v1__';
const watchProvenanceKey = 'vellum_watch_import';

Future<String> _digest(String value) async {
  final hash = await Sha256().hash(utf8.encode(value));
  return hash.bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
}

Future<String> _opaqueId(String kind, String value) async =>
    '$kind-${(await _digest(value)).substring(0, 40)}';

String _limited(String value, [int max = 120]) => String.fromCharCodes(
  value.replaceAll(RegExp(r'[\x00-\x1f\x7f]'), ' ').runes.take(max),
);

/// Pairing information is scoped to the current encrypted profile only.
class WatchPairing {
  WatchPairing(this.store);
  final EncryptedObjectStore store;
  Future<String> token() async {
    final prior = await store.read(_tokenKey);
    if (prior != null) {
      final token = utf8.decode(prior);
      if (RegExp(r'^[A-Za-z0-9_-]{43}$').hasMatch(token)) return token;
    }
    final token = newWatchToken();
    await store.write(_tokenKey, Uint8List.fromList(utf8.encode(token)));
    return token;
  }

  Future<void> reset() async {
    // Revoke the old token before removing the paired device.
    await store.write(
      _tokenKey,
      Uint8List.fromList(utf8.encode(newWatchToken())),
    );
    await store.remove(_pairedDeviceKey);
  }

  Future<String?> device() async {
    final data = await store.read(_pairedDeviceKey);
    return data == null ? null : utf8.decode(data);
  }

  Future<void> pair(String deviceId) =>
      store.write(_pairedDeviceKey, Uint8List.fromList(utf8.encode(deviceId)));
}

class _WatchCollection {
  const _WatchCollection(this.section, this.note);
  final LifeSection section;
  final ParsedNote note;
  List<String> get actions =>
      (section.key == 'arachnids' ? careActions : section.actions)
          .take(12)
          .toList();
}

/// Translates only whitelisted watch operations into existing Vellum save
/// workflows. No client-supplied path can directly write a note.
class VaultWatchBridge implements WatchBridgeBackend {
  VaultWatchBridge({
    required VaultController vault,
    required SyncController sync,
    required TaskController tasks,
    required bool Function() sessionAvailable,
  }) : this._(vault, sync, tasks, sessionAvailable);

  VaultWatchBridge._(
    this._vault,
    this._sync,
    this._tasks,
    this._sessionAvailable,
  ) : _store = _vault.store;
  final VaultController _vault;
  final SyncController _sync;
  final TaskController _tasks;
  final bool Function() _sessionAvailable;
  final EncryptedObjectStore _store;

  WatchPairing get pairing => WatchPairing(_store);
  @override
  bool get available =>
      _sessionAvailable() && _vault.ready && identical(_store, _vault.store);

  void _requireAvailable() {
    if (!available) throw StateError('Watch session unavailable');
  }

  @override
  Future<String?> pairedDevice() {
    _requireAvailable();
    return pairing.device();
  }

  @override
  Future<void> pairDevice(String id) async {
    _requireAvailable();
    final prior = await pairing.device();
    if (prior != null && prior != id) throw StateError('Already paired');
    _requireAvailable();
    await pairing.pair(id);
  }

  Future<String> _receiptKey(String device, String id) async =>
      '__vellum_watch_receipt_v1__${await _digest('$device\u0000$id')}';

  @override
  Future<String?> readReceipt(String device, String id) async {
    _requireAvailable();
    final bytes = await _store.read(await _receiptKey(device, id));
    return bytes == null ? null : utf8.decode(bytes);
  }

  @override
  Future<void> saveReceipt(String device, String id, String fingerprint) async {
    _requireAvailable();
    await _store.write(
      await _receiptKey(device, id),
      Uint8List.fromList(utf8.encode(fingerprint)),
    );
  }

  bool _eligibleTask(TaskDefinition task) => !lifeExcluded(task.path);

  Iterable<_WatchCollection> _collections() sync* {
    for (final section in lifeSections) {
      if (section.key != 'arachnids' && section.actions.isEmpty) continue;
      for (final note in _vault.index.notes) {
        if (!lifeExcluded(note.document.path) && section.includes(note)) {
          yield _WatchCollection(section, note);
        }
      }
    }
  }

  Future<String> _taskId(TaskDefinition task) => _opaqueId('task', task.id);
  Future<String> _collectionId(_WatchCollection collection) => _opaqueId(
    'collection',
    '${collection.section.key}\u0000${collection.note.document.path}',
  );
  Future<String> _actionId(_WatchCollection c, String action) =>
      _opaqueId('action', '${c.section.key}\u0000$action');

  @override
  Future<Map<String, Object?>> snapshot() async {
    _requireAvailable();
    final tasks = <Map<String, Object?>>[];
    // Keep active tasks first and include a few completed tasks for review.
    final active = _tasks.select(TaskView.all).where(_eligibleTask).take(20);
    final complete = _tasks
        .select(TaskView.completed)
        .where(_eligibleTask)
        .take(4);
    for (final task in [...active, ...complete]) {
      tasks.add({
        'id': await _taskId(task),
        'title': _limited(task.title),
        'completed': task.completed,
      });
    }

    // Round-robin categories so a large single collection cannot hide all others.
    final groups = <String, List<_WatchCollection>>{};
    for (final c in _collections()) {
      groups.putIfAbsent(c.section.key, () => []).add(c);
    }
    final ordered = <_WatchCollection>[];
    for (var index = 0; ordered.length < 24; index++) {
      var any = false;
      for (final group in groups.values) {
        if (group.length <= index) continue;
        any = true;
        ordered.add(group[index]);
        if (ordered.length == 24) break;
      }
      if (!any) break;
    }
    final collections = <Map<String, Object?>>[];
    for (final item in ordered) {
      collections.add({
        'id': await _collectionId(item),
        'title': _limited(lifeTitle(item.note)),
        'kind': item.section.key,
        'actions': [
          for (final action in item.actions)
            {'id': await _actionId(item, action), 'title': _limited(action)},
        ],
      });
    }
    final events = <Map<String, Object?>>[];
    // Avoid sharing technical edit entries or event detail. Only bounded titles.
    for (final event
        in lifeHistory(_vault.index.notes)
            .where(
              (e) =>
                  !lifeExcluded(e.path) &&
                  !['edit', 'archive'].contains(e.type),
            )
            .take(20)) {
      final id = await _opaqueId(
        'event',
        '${event.path}\u0000${event.date.toIso8601String()}\u0000${event.title}',
      );
      events.add({
        'id': id,
        'title': _limited(event.title),
        'type': event.type,
        'at': event.hasTime
            ? event.date.toUtc().toIso8601String()
            : lifeDay(event.date),
        'hasTime': event.hasTime,
      });
    }
    final snapshot = <String, Object?>{
      'tasks': tasks,
      'collections': collections,
      'events': events,
    };
    // Keep room for acknowledgments, errors and transport framing in Zepp's
    // low-memory connection. Drop lower-priority collection rows first.
    while (utf8.encode(jsonEncode(snapshot)).length > 20 * 1024) {
      if (collections.isNotEmpty) {
        collections.removeLast();
      } else if (events.isNotEmpty) {
        events.removeLast();
      } else if (tasks.isNotEmpty) {
        tasks.removeLast();
      } else {
        break;
      }
    }
    _requireAvailable();
    return snapshot;
  }

  Future<void> _save(String path, String source, {String? expected}) async {
    _requireAvailable();
    final current = await _vault.read(path);
    if (current?.text != expected) {
      throw StateError('Note changed while applying watch operation');
    }
    _requireAvailable();
    if (current == null) {
      await _sync.saveNewNoteIfAbsent(path, source, expectedStore: _store);
    } else {
      final hash = current.contentHash ??
          base64UrlEncode((await Sha256().hash(current.bytes)).bytes);
      _requireAvailable();
      await _sync.saveEditedNote(path, source, expectedHash: hash, expectedStore: _store);
    }
    // Sync may queue remote writes or report a WebDAV conflict. The watch
    // acknowledgement is for the local encrypted save, not remote completion.
    _requireAvailable();
    if ((await _vault.read(path))?.text != source) {
      throw StateError('Local note was not saved');
    }
  }

  Future<ParsedNote?> _uniqueTask(String id) async {
    ParsedNote? found;
    for (final task in _tasks.tasks.where(_eligibleTask)) {
      if (await _taskId(task) != id) continue;
      if (found != null) throw StateError('Ambiguous task');
      found = task.note;
    }
    return found;
  }

  @override
  Future<void> applyOperation(String device, WatchOperation operation) async {
    _requireAvailable();
    final marker = await _opaqueId('watch', '$device\u0000${operation.id}');
    final payload = operation.payload;
    switch (operation.kind) {
      case 'task.set_completed':
        final target = await _uniqueTask(payload['taskId'] as String);
        if (target == null) throw StateError('Task unavailable');
        final task = TaskDefinition.fromNote(target);
        final desired = payload['completed'] as bool;
        if (task.completed != desired) {
          _requireAvailable();
          // Do not force blocked tasks, preserve recurrence and reminders.
          await _tasks.setComplete(task, desired);
          _requireAvailable();
          final saved = await _vault.read(task.path);
          if (saved == null ||
              TaskDefinition.fromNote(
                    _vault.parser.validate(saved),
                  ).completed !=
                  desired) {
            throw StateError('Task was not saved');
          }
        }
      case 'collection.action':
        _WatchCollection? match;
        for (final c in _collections()) {
          if (await _collectionId(c) == payload['collectionId']) {
            if (match != null) throw StateError('Ambiguous collection');
            match = c;
          }
        }
        if (match == null) throw StateError('Collection unavailable');
        String? action;
        for (final a in match.actions) {
          if (await _actionId(match, a) == payload['actionId']) action = a;
        }
        if (action == null) throw StateError('Action unavailable');
        final at = operation.at.toLocal();
        if (match.section.key == 'arachnids') {
          final old = await _vault.read(careJournalPath);
          if (old == null) throw StateError('Care journal unavailable');
          if (old.text.contains(marker)) return;
          final id = lifeText(match.note.frontmatter['id']);
          if (id.isEmpty) throw StateError('Specimen ID missing');
          await _save(
            careJournalPath,
            appendCareJournal(
              old.text,
              path: match.note.document.path,
              id: id,
              action: action,
              at: at,
              comment: 'Vellum Watch · $marker',
            ),
            expected: old.text,
          );
        } else {
          final path =
              '$actionJournalFolder/${lifeDay(at)}-${match.section.key}-$marker.md';
          if (await _alreadyWritten(path, marker)) return;
          await _save(
            path,
            lifeMarkdown({
              'type': 'vault-action',
              'section': match.section.key,
              'target_path': match.note.document.path,
              'target_title': lifeTitle(match.note),
              'action': action,
              'day': lifeDay(at),
              'occurred_at': operation.at.toIso8601String(),
              'created': DateTime.now().toUtc().toIso8601String(),
              'comment': 'Vellum Watch',
              'watch_operation': marker,
            }, action),
          );
        }
      case 'event.add':
        final title = (payload['title'] as String).trim();
        final path =
            '$lifeEventsFolder/${lifeDay(operation.at.toLocal())}-$marker.md';
        if (await _alreadyWritten(path, marker)) return;
        await _save(
          path,
          lifeMarkdown({
            'type': 'life-event',
            'title': title,
            'occurred_at': operation.at.toIso8601String(),
            'created': DateTime.now().toUtc().toIso8601String(),
            'comment': 'Vellum Watch',
            'watch_operation': marker,
          }, title),
        );
      default:
        throw StateError('Unsupported operation');
    }
  }

  Future<bool> _alreadyWritten(String path, String marker) async {
    final existing = await _vault.read(path);
    if (existing == null) return false;
    final parsed = _vault.parser.validate(existing);
    if (parsed.frontmatter['watch_operation'] != marker) {
      throw StateError('Existing file does not belong to watch operation');
    }
    return true;
  }

  Future<String> _dailyPath(DateTime day) async {
    // Bridge imports may run without the app's normal main() initialization.
    // The local data loader initializes every bundled locale synchronously.
    await initializeDateFormatting('en');
    final dayString = lifeDay(day);
    final canonical =
        'Daily/${DateFormat('dd MMMM yyyy', 'en').format(day)}.md';
    if (await _vault.read(canonical) != null) return canonical;
    // A renamed daily with the same explicit date remains the source of truth.
    final candidates = _vault.index.notes
        .where(
          (note) =>
              note.type == VaultEntityType.daily &&
              !lifeExcluded(note.document.path) &&
              note.date != null &&
              lifeDay(note.date!) == dayString,
        )
        .toList();
    if (candidates.length > 1) throw StateError('Ambiguous daily note');
    if (candidates.length == 1) return candidates.single.document.path;
    _requireAvailable();
    return DailyNoteService(_vault, (path, source) async {
      _requireAvailable();
      await _sync.saveNewNoteIfAbsent(path, source, expectedStore: _store);
    }).create(date: day);
  }

  @override
  Future<void> applyHealth(String device, WatchHealthSample health) async {
    _requireAvailable();
    final hasDaily =
        health.steps != null ||
        health.sleepMinutes != null ||
        health.calories != null ||
        health.heartRate != null;
    if (hasDaily) {
      final path = await _dailyPath(health.date);
      final original = await _vault.read(path);
      if (original == null) throw StateError('Daily note unavailable');
      final parsed = _vault.parser.validate(original);
      final rawPrevious = parsed.frontmatter[watchProvenanceKey];
      if (rawPrevious != null && rawPrevious is! Map) {
        throw StateError('Invalid watch provenance');
      }
      final previous = rawPrevious is Map
          ? Map<String, Object?>.from(rawPrevious)
          : <String, Object?>{};
      final changes = watchHealthUpdates(
        current: parsed.frontmatter,
        previous: previous,
        deviceId: device,
        sample: health,
      );
      if (changes.fields.isNotEmpty) {
        var source = original.text;
        for (final entry in changes.fields.entries) {
          source = _vault.parser.updateFrontmatter(source, [
            entry.key,
          ], entry.value);
        }
        source = _vault.parser.updateFrontmatter(source, [
          watchProvenanceKey,
        ], changes.provenance);
        await _save(path, source, expected: original.text);
      }
    }

    for (final workout in health.workouts) {
      // Only real start and duration are available. Never invent sport type,
      // route, calories, pace, or heart-rate data for this workout.
      final started = workout.startedAt.toUtc();
      final path =
          'Areas/Health/Traning/Watch/${started.millisecondsSinceEpoch}.md';
      final old = await _vault.read(path);
      if (old != null) {
        final parsed = _vault.parser.validate(old);
        if (parsed.frontmatter['type'] != 'watch-workout' ||
            parsed.frontmatter['started_at'] != started.toIso8601String()) {
          throw StateError('Workout path collision');
        }
        continue;
      }
      await _save(
        path,
        lifeMarkdown(
          {
            'type': 'watch-workout',
            'title': 'Тренировка · Vellum Watch',
            'date': lifeDay(started.toLocal()),
            'created': started.toIso8601String(),
            'started_at': started.toIso8601String(),
            'duration_seconds': workout.durationSeconds,
            'source': 'zepp-watch',
            'device_id': device,
          },
          'Тренировка · Vellum Watch',
          'Тип тренировки не передан устройством.',
        ),
      );
    }
  }
}
