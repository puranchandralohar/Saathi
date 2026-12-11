import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/strings.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import 'reminder_model.dart';
import 'reminder_repo.dart';
import 'reminders_screen.dart';

/// Add or change a reminder. Also used by family mode (with [onSave] going to the server).
class EditReminderScreen extends ConsumerStatefulWidget {
  final Reminder? existing;
  final bool isNew;
  final Future<void> Function(Reminder r)? onSave;
  final Future<void> Function(Reminder r)? onDelete;

  const EditReminderScreen({super.key, this.existing, this.isNew = false, this.onSave, this.onDelete});

  @override
  ConsumerState<EditReminderScreen> createState() => _EditReminderScreenState();
}

class _EditReminderScreenState extends ConsumerState<EditReminderScreen> {
  late final TextEditingController _title = TextEditingController(text: widget.existing?.title ?? '');
  late String _kind = widget.existing?.kind ?? 'medicine';
  late TimeOfDay _time = widget.existing != null
      ? TimeOfDay(hour: widget.existing!.hour, minute: widget.existing!.minute)
      : const TimeOfDay(hour: 8, minute: 0);
  late String _days = widget.existing?.days ?? '1234567';
  late DateTime? _once = widget.existing?.onceDate != null ? DateTime.tryParse(widget.existing!.onceDate!) : null;
  bool _saving = false;

  bool get _editing => widget.existing != null && !widget.isNew;

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  Future<void> _pickTime() async {
    final t = await showTimePicker(
      context: context,
      initialTime: _time,
      initialEntryMode: TimePickerEntryMode.dial,
      builder: (ctx, child) => MediaQuery(data: MediaQuery.of(ctx).copyWith(alwaysUse24HourFormat: false), child: child!),
    );
    if (t != null) setState(() => _time = t);
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final d = await showDatePicker(context: context, firstDate: DateTime(now.year, now.month, now.day), lastDate: now.add(const Duration(days: 365)), initialDate: _once ?? now);
    if (d != null) setState(() => _once = d);
  }

  Future<void> _save() async {
    final title = _title.text.trim();
    if (title.isEmpty) {
      tellUser(context, tr('need_title'));
      return;
    }
    setState(() => _saving = true);
    final time = '${_time.hour.toString().padLeft(2, '0')}:${_time.minute.toString().padLeft(2, '0')}';
    final base = widget.existing ?? ReminderRepo.newReminder(title: title, kind: _kind, time: time);
    final r = base.copyWith(
      title: title,
      kind: _kind,
      time: time,
      days: _days.isEmpty ? '1234567' : _days,
      onceDate: _once != null ? dateKeyOf(_once!) : null,
      clearOnce: _once == null,
    );
    try {
      if (widget.onSave != null) {
        await widget.onSave!(r);
      } else {
        await ReminderRepo.save(r);
        await remindersChanged(ref);
      }
      if (!mounted) return;
      tellUser(context, tr('reminder_saved'));
      Navigator.pop(context, true);
    } catch (_) {
      if (mounted) tellUser(context, tr('something_wrong'));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _delete() async {
    if (!await confirmDialog(context, tr('delete_confirm'), yes: tr('delete'), no: tr('cancel'))) return;
    final r = widget.existing!;
    if (widget.onDelete != null) {
      await widget.onDelete!(r);
    } else {
      await ReminderRepo.delete(r.id);
      await remindersChanged(ref);
    }
    if (mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return SaathiPage(
      title: _editing ? tr('edit') : tr('add_reminder'),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Text(tr('reminder_name'), style: text.titleLarge),
          const SizedBox(height: 8),
          TextField(
            controller: _title,
            style: text.bodyLarge,
            textCapitalization: TextCapitalization.sentences,
            maxLength: 80,
            decoration: InputDecoration(hintText: tr('reminder_name_hint')),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              for (final k in ['medicine', 'routine', 'appointment'])
                ChoiceChip(
                  label: Padding(padding: const EdgeInsets.all(8), child: Text(tr('kind_$k'), style: const TextStyle(fontSize: 20))),
                  selected: _kind == k,
                  onSelected: (_) => setState(() => _kind = k),
                ),
            ],
          ),
          const SizedBox(height: 24),
          Text(tr('time_label'), style: text.titleLarge),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: _pickTime,
            icon: const Icon(Icons.access_time_rounded, size: 36),
            label: Text(formatTime(_time.hour, _time.minute), style: const TextStyle(fontSize: 32, fontWeight: FontWeight.w800)),
            style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(88)),
          ),
          const SizedBox(height: 24),
          Text(tr('repeat_label'), style: text.titleLarge),
          const SizedBox(height: 8),
          SegmentedButton<bool>(
            segments: [
              ButtonSegment(value: false, label: Padding(padding: const EdgeInsets.all(10), child: Text(tr('every_day'), style: const TextStyle(fontSize: 20)))),
              ButtonSegment(value: true, label: Padding(padding: const EdgeInsets.all(10), child: Text(tr('only_once'), style: const TextStyle(fontSize: 20)))),
            ],
            selected: {_once != null},
            onSelectionChanged: (v) {
              if (v.first) {
                _pickDate();
              } else {
                setState(() => _once = null);
              }
            },
          ),
          const SizedBox(height: 12),
          if (_once != null)
            OutlinedButton.icon(
              onPressed: _pickDate,
              icon: const Icon(Icons.calendar_month_rounded, size: 32),
              label: Text(formatDay(_once!), style: const TextStyle(fontSize: 24)),
            )
          else
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (var d = 1; d <= 7; d++)
                  FilterChip(
                    label: Padding(padding: const EdgeInsets.all(6), child: Text(weekdayName(d), style: const TextStyle(fontSize: 18))),
                    selected: _days.contains('$d'),
                    onSelected: (on) => setState(() {
                      final set = _days.split('').toSet();
                      on ? set.add('$d') : set.remove('$d');
                      if (set.isEmpty) set.add('$d');
                      _days = (set.toList()..sort()).join();
                    }),
                  ),
              ],
            ),
          const SizedBox(height: 32),
          FilledButton.icon(
            onPressed: _saving ? null : _save,
            icon: const Icon(Icons.check_rounded, size: 32),
            label: Text(tr('save')),
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(76)),
          ),
          if (_editing) ...[
            const SizedBox(height: 16),
            OutlinedButton.icon(
              onPressed: _delete,
              icon: const Icon(Icons.delete_rounded, size: 30, color: SaathiColors.sos),
              label: Text(tr('delete'), style: const TextStyle(color: SaathiColors.sos)),
              style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(68), side: const BorderSide(color: SaathiColors.sos, width: 2)),
            ),
          ],
          const SizedBox(height: 24),
        ],
      ),
    );
  }
}
