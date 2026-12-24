import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/vault/life_hub.dart';
import '../../core/vault/plant_care_batch_service.dart';
import '../../core/vault/vault_models.dart';

typedef PlantBatchWriter = Future<PlantBatchResult> Function(
  List<ParsedNote> plants, String action, DateTime at, String comment,
  void Function(int completed, int total) onProgress,
);

Future<void> showPlantBatchCare(BuildContext context, WidgetRef ref, List<ParsedNote> notes) async {
  final vault = ref.read(vaultControllerProvider);
  final sync = ref.read(syncControllerProvider);
  final session = ref.read(sessionControllerProvider);
  if (!vault.ready || session.locked || session.busy) return;
  final store = vault.store;
  final profile = session.activeProfileId;
  final service = PlantCareBatchService(vault, sync);
  final count = await showDialog<int>(
    context: context,
    barrierDismissible: false,
    builder: (_) => PlantBatchEditor(
      notes: notes,
      write: (plants, action, at, comment, progress) {
        if (!context.mounted || !vault.ready || !identical(vault.store, store) ||
            session.locked || session.busy || session.activeProfileId != profile) {
          throw StateError('Хранилище было переключено. Откройте форму заново.');
        }
        return service.record(plants: plants, action: action, at: at,
          expectedStore: store, comment: comment, onProgress: progress);
      },
    ),
  );
  if (count != null && count > 0 && context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text('Записано локально: $count растений'),
    ));
  }
}

class PlantBatchEditor extends StatefulWidget {
  const PlantBatchEditor({required this.notes, required this.write, super.key});
  final List<ParsedNote> notes;
  final PlantBatchWriter write;

  @override
  State<PlantBatchEditor> createState() => _PlantBatchEditorState();
}

class _PlantBatchEditorState extends State<PlantBatchEditor> {
  final _selection = <String>{};
  final _saved = <String>{};
  final _comment = TextEditingController();
  String _query = '';
  String? _action, _error;
  DateTime _date = DateTime.now();
  bool _busy = false;
  int _done = 0, _total = 0;

  @override
  void dispose() {
    _comment.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final day = await showDatePicker(context: context, firstDate: DateTime(2000),
      lastDate: DateTime.now(), initialDate: _date);
    if (mounted && day != null) {
      setState(() => _date = DateTime(day.year,day.month,day.day,_date.hour,_date.minute));
    }
  }

  Future<void> _submit() async {
    if (_busy || _action == null || _selection.isEmpty) return;
    final selected = widget.notes.where((note) => _selection.contains(note.document.path)).toList();
    setState(() { _busy = true; _error = null; _done = 0; _total = selected.length; });
    try {
      final result = await widget.write(selected, _action!, _date, _comment.text, (done, total) {
        if (mounted) setState(() { _done = done; _total = total; });
      });
      if (!mounted) return;
      setState(() {
        _saved.addAll(result.completed);
        _selection.removeAll(result.completed);
        _error = result.error;
        _busy = false;
      });
      if (result.remaining.isEmpty && result.error == null) {
        Navigator.of(context).pop(_saved.length);
      }
    } catch (error) {
      if (mounted) setState(() { _error = error.toString(); _busy = false; });
    }
  }

  @override
  Widget build(BuildContext context) {
    final section = lifeSections.firstWhere((s) => s.key == 'plants');
    final shown = widget.notes.where((n) => [
      lifeTitle(n), ...section.fields.map((k) => lifeText(lifeField(n,k))),
    ].join(' ').toLowerCase().contains(_query.toLowerCase().trim())).toList();
    return PopScope(
      canPop: !_busy,
      child: AlertDialog(
        title: const Text('Групповой уход за растениями'),
        content: SizedBox(
          width: 460,
          child: SingleChildScrollView(child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text('Отметьте только растения, за которыми уже выполнен уход.'),
              const SizedBox(height: 12),
              Text('Выбрано: ${_selection.length} · Записано: ${_saved.length}'),
              TextField(
                enabled: !_busy,
                decoration: const InputDecoration(prefixIcon: Icon(Icons.search), labelText: 'Поиск растений'),
                onChanged: (value) => setState(() => _query = value),
              ),
              Wrap(spacing: 4, children: [
                TextButton(onPressed: _busy || shown.isEmpty ? null : () => setState(
                  () => _selection.addAll(shown.map((n) => n.document.path).where((p) => !_saved.contains(p))),
                ), child: const Text('Выбрать видимые')),
                TextButton(onPressed: _busy || _selection.isEmpty ? null : () => setState(_selection.clear),
                  child: const Text('Снять выбор')),
              ]),
              for (final note in shown)
                CheckboxListTile(
                  key: ValueKey(note.document.path),
                  title: Text(lifeTitle(note)),
                  subtitle: _saved.contains(note.document.path) ? const Text('Записано') : null,
                  contentPadding: EdgeInsets.zero, dense: true,
                  controlAffinity: ListTileControlAffinity.leading,
                  value: _saved.contains(note.document.path) || _selection.contains(note.document.path),
                  onChanged: _busy || _saved.contains(note.document.path) ? null : (value) => setState(() {
                    if (value == true) { _selection.add(note.document.path); }
                    else { _selection.remove(note.document.path); }
                  }),
                ),
              const SizedBox(height: 8),
              DropdownButtonFormField<String>(
                isExpanded: true, initialValue: _action,
                decoration: const InputDecoration(labelText: 'Действие'),
                items: [for (final action in section.actions) DropdownMenuItem(value: action, child: Text(action))],
                onChanged: _busy || _saved.isNotEmpty ? null : (value) => setState(() => _action = value),
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(onPressed: _busy || _saved.isNotEmpty ? null : _pickDate,
                icon: const Icon(Icons.calendar_today), label: Text(lifeDay(_date))),
              TextField(controller: _comment, enabled: !_busy,
                readOnly: _saved.isNotEmpty,
                maxLines: 3, decoration: const InputDecoration(labelText: 'Общий комментарий')),
              if (_busy) ...[
                const SizedBox(height: 12),
                LinearProgressIndicator(value: _total == 0 ? null : _done / _total),
                Text('Записано $_done из $_total'),
              ],
              if (_error != null) Padding(padding: const EdgeInsets.only(top: 12),
                child: Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error))),
            ],
          )),
        ),
        actions: [
          TextButton(onPressed: _busy ? null : () => Navigator.pop(context, _saved.length),
            child: Text(_saved.isEmpty ? 'Отмена' : 'Закрыть')),
          FilledButton(onPressed: _busy || _action == null || _selection.isEmpty ? null : _submit,
            child: Text(_saved.isEmpty ? 'Записать уход' : 'Записать оставшиеся')),
        ],
      ),
    );
  }
}
