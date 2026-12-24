import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/vault/care_check_plan.dart';
import '../../core/vault/life_hub.dart';
import '../../core/vault/vault_models.dart';

typedef CarePlanRecord = (ParsedNote, CareCheckPlan);

/// The form is isolated from persistence; cancel and validation never write.
class CareCheckPlanEditor extends StatefulWidget {
  const CareCheckPlanEditor({
    required this.section,
    required this.target,
    required this.action,
    this.existing,
    super.key,
  });
  final LifeSection section;
  final ParsedNote target;
  final String action;
  final CareCheckPlan? existing;

  @override
  State<CareCheckPlanEditor> createState() => _CareCheckPlanEditorState();
}

class _CareCheckPlanEditorState extends State<CareCheckPlanEditor> {
  late final TextEditingController days;
  late final TextEditingController first;
  late bool paused;
  String? error;

  @override
  void initState() {
    super.initState();
    days = TextEditingController(text: widget.existing?.intervalDays.toString() ?? '');
    first = TextEditingController(text: widget.existing?.firstCheck ?? '');
    paused = widget.existing?.paused ?? false;
  }

  @override
  void dispose() {
    days.dispose();
    first.dispose();
    super.dispose();
  }

  void submit() {
    final plan = CareCheckPlan(
      section: widget.section.key,
      targetPath: widget.target.document.path,
      action: widget.action,
      intervalDays: int.tryParse(days.text.trim()) ?? 0,
      firstCheck: first.text.trim(),
      paused: paused,
    );
    if (!validCareCheckPlan(plan)) {
      setState(() => error = 'Укажите интервал от 1 до 3650 дней и настоящую дату.');
      return;
    }
    Navigator.pop(context, plan);
  }

  Future<void> pickDate() async {
    final now = DateTime.now();
    final parsed = parseCareCheckDay(first.text.trim());
    final minimum = DateTime(1900), maximum = DateTime(2100,12,31);
    final candidate = parsed == null ? now : DateTime(parsed.year, parsed.month, parsed.day);
    final initial = candidate.isBefore(minimum) || candidate.isAfter(maximum) ? now : candidate;
    final date = await showDatePicker(context: context, firstDate: minimum,
      lastDate: maximum, initialDate: initial);
    if (!mounted || date == null) return;
    first.text = lifeDay(date);
    setState(() => error = null);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    insetPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 16),
    scrollable: true,
    title: const Text('План проверки'),
    content: SizedBox(
      width: 420,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(lifeTitle(widget.target), style: Theme.of(context).textTheme.titleMedium),
          Text(widget.action),
          const SizedBox(height: 8),
          const Text('Ваш интервал проверки. Это не рекомендация по кормлению или поливу.'),
          const SizedBox(height: 12),
          TextField(
            controller: days,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            decoration: const InputDecoration(labelText: 'Интервал, дней'),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: first,
            decoration: InputDecoration(labelText: 'Первая проверка',
              hintText: 'ГГГГ-ММ-ДД',
              suffixIcon: IconButton(tooltip: 'Выбрать дату', icon: const Icon(Icons.calendar_today), onPressed: pickDate)),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Пауза'),
            subtitle: const Text('Не учитывать в списке проверок'),
            value: paused, onChanged: (value) => setState(() => paused = value),
          ),
          if (error != null)
            Text(error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
        ],
      ),
    ),
    actions: [
      TextButton(onPressed: () => Navigator.pop(context), child: const Text('Отмена')),
      FilledButton(onPressed: submit, child: const Text('Сохранить план')),
    ],
  );
}

Future<void> editCareCheckPlan(
  BuildContext context,
  WidgetRef ref,
  LifeSection section,
  ParsedNote target,
  String action,
  List<CarePlanRecord> records,
) async {
  final vault = ref.read(vaultControllerProvider);
  final session = ref.read(sessionControllerProvider);
  final sync = ref.read(syncControllerProvider);
  if (!vault.ready || session.locked || session.busy) return;
  if (records.length > 1) {
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text(
      'Есть несколько планов для этого действия. Сначала устраните дубликаты в хранилище.')));
    return;
  }
  final existing = records.singleOrNull;
  final activeProfile = session.activeProfileId;
  final store = vault.store;
  bool current() => context.mounted && vault.ready && !session.locked &&
    !session.busy && session.activeProfileId == activeProfile && identical(vault.store, store);

  final result = await showDialog<CareCheckPlan>(
    context: context,
    builder: (_) => CareCheckPlanEditor(section: section, target: target,
      action: action, existing: existing?.$2),
  );
  if (result == null || !current()) return;
  try {
    final path = await carePlanPath(result);
    if (!current()) return;
    final liveTarget = await vault.read(target.document.path);
    if (!current()) return;
    if (liveTarget == null || !section.includes(vault.parser.parse(liveTarget))) {
      throw StateError('Карточка больше не существует');
    }
    final livePlan = await vault.read(path);
    if (!current()) return;
    if (existing == null ? livePlan != null
        : existing.$1.document.path != path || livePlan?.text != existing.$1.document.text) {
      throw StateError('План изменился или повреждён. Обновите список перед сохранением.');
    }
    await sync.saveNote(path, serializeCareCheckPlan(result));
  } catch (e) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Не удалось сохранить план: $e')));
    }
  }
}
