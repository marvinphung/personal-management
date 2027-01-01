import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../app/widgets.dart';
import '../../app/providers.dart';
import '../../app/theme.dart';
import '../../core/database/record.dart';
import 'calendar_models.dart';
import 'calendar_service.dart';

const _weekdayNames = ['T2', 'T3', 'T4', 'T5', 'T6', 'T7', 'CN'];
const _frequencyNames = {
  'none': 'Không',
  'daily': 'Hằng ngày',
  'weekly': 'Hằng tuần',
  'monthly': 'Hằng tháng',
  'yearly': 'Hằng năm',
};
const _frequencyUnits = {
  'daily': 'ngày',
  'weekly': 'tuần',
  'monthly': 'tháng',
  'yearly': 'năm',
};
String _dayLabel(DateTime d) {
  final day = formatDay(d).split('-');
  final year = d.year == DateTime.now().year ? '' : '/${d.year}';
  return '${_weekdayNames[d.weekday - 1]}, ${day[2]}/${day[1]}$year';
}

/// Creates an event or note on [day], or edits exactly one of [event]/[note].
Future<void> showCalendarEntryForm(
  BuildContext context, {
  required DateTime day,
  bool asNote = false,
  CalendarOccurrence? event,
  Record? note,
}) => showModalBottomSheet<void>(
  context: context,
  useRootNavigator: true,
  isScrollControlled: true,
  useSafeArea: true,
  enableDrag: false,
  constraints: const BoxConstraints(maxWidth: 560),
  builder: (_) => CalendarEntryForm(
    day: day,
    asNote: asNote || note != null,
    event: event,
    note: note,
  ),
);

class CalendarEntryForm extends ConsumerStatefulWidget {
  final DateTime day;
  final bool asNote;
  final CalendarOccurrence? event;
  final Record? note;
  const CalendarEntryForm({
    super.key,
    required this.day,
    this.asNote = false,
    this.event,
    this.note,
  });
  @override
  ConsumerState<CalendarEntryForm> createState() => _CalendarEntryFormState();
}

class _CalendarEntryFormState extends ConsumerState<CalendarEntryForm> {
  final title = TextEditingController(),
      eventNote = TextEditingController(),
      content = TextEditingController();
  late bool asNote = widget.asNote;
  bool allDay = false, pinned = false, showNote = false, busy = false;
  bool startWrong = false, endWrong = false, typingTime = false;
  late DateTime start, end, noteDay;
  String color = 'teal', frequency = 'none';
  int interval = 1;
  Set<int> weekdays = {};
  DateTime? until;
  String? error;
  late final String _initial;
  bool get editing => widget.event != null || widget.note != null;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now(), day = wallDay(widget.day);
    // Today starts at the next full hour; late evening rolls into tomorrow.
    start = day == wallDay(now)
        ? day.add(Duration(hours: now.hour + 1))
        : day.add(const Duration(hours: 9));
    end = start.add(const Duration(hours: 1));
    noteDay = day;
    final saved = ref.read(preferencesProvider).getString('calendar.color');
    if (eventColors.containsKey(saved)) color = saved!;
    final o = widget.event, n = widget.note;
    if (o != null) {
      final e = o.event;
      title.text = o.title;
      eventNote.text = e.text('note');
      showNote = eventNote.text.isNotEmpty;
      allDay = o.allDay;
      start = o.start;
      // The form shows the last included day for all-day events.
      end = allDay ? addDays(o.end, -1) : o.end;
      color = e.text('color');
      frequency = e.text('repeat_freq');
      interval = e.data['repeat_interval'] as int;
      weekdays = {...(e.data['repeat_weekdays'] as List).cast<int>()};
      until = e.data['repeat_until'] == null
          ? null
          : DateTime.parse('${e.text('repeat_until')}T00:00:00Z');
    }
    if (n != null) {
      title.text = n.text('title');
      content.text = n.text('content');
      pinned = n.flag('is_pinned');
      noteDay = wallDay(n.date('reminder_at'));
    }
    _initial = _snapshot();
  }

  @override
  void dispose() {
    title.dispose();
    eventNote.dispose();
    content.dispose();
    super.dispose();
  }

  String _snapshot() => [
    title.text,
    eventNote.text,
    content.text,
    allDay,
    pinned,
    startWrong,
    endWrong,
    start,
    end,
    noteDay,
    color,
    frequency,
    interval,
    weekdays.toList()..sort(),
    until,
  ].join('\u0000');

  Map<String, dynamic> _eventValues() {
    final a = allDay ? wallDay(start) : start;
    return {
      'title': title.text.trim(),
      'note': eventNote.text.trim().isEmpty ? null : eventNote.text.trim(),
      'color': color,
      'all_day': allDay,
      'starts_at': formatWall(a),
      'ends_at': formatWall(allDay ? addDays(wallDay(end), 1) : end),
      'repeat_freq': frequency,
      'repeat_interval': frequency == 'none' ? 1 : interval,
      'repeat_weekdays': frequency == 'weekly'
          ? (weekdays.toList()..sort())
          : <int>[],
      'repeat_until': frequency == 'none' || until == null
          ? null
          : formatDay(until!),
    };
  }

  String? _problem() {
    if (asNote) {
      return title.text.trim().isEmpty && content.text.trim().isEmpty
          ? 'Nhập tiêu đề hoặc nội dung ghi chú.'
          : null;
    }
    if (title.text.trim().isEmpty) return 'Nhập tiêu đề sự kiện.';
    return _timeProblem();
  }

  String? _timeProblem() {
    if (!allDay && (startWrong || endWrong)) {
      return 'Giờ phải từ 00:00 đến 23:59, ví dụ 19:30.';
    }
    final invalid = allDay
        ? wallDay(end).isBefore(wallDay(start))
        : end.isBefore(start);
    if (invalid) return 'Kết thúc phải sau bắt đầu.';
    if (frequency != 'none' &&
        until != null &&
        until!.isBefore(wallDay(start))) {
      return 'Ngày kết thúc lặp phải sau ngày bắt đầu.';
    }
    return null;
  }

  Future<void> _save() async {
    if (busy) return;
    final problem = _problem();
    if (problem != null) return setState(() => error = problem);
    final o = widget.event, values = _eventValues();
    bool? all = true;
    if (!asNote &&
        o != null &&
        o.recurring &&
        !CalendarService.ruleChanged(o.event, values)) {
      all = await askRepeatScope(context, 'Lưu thay đổi cho');
      if (all == null) return;
    }
    if (!asNote &&
        o != null &&
        all &&
        CalendarService.resetsExclusions(o, values)) {
      if (!mounted ||
          !await _confirm(
            'Đổi lịch lặp?',
            'Những lần đã xóa hoặc sửa riêng trước đây sẽ được tính lại và có thể hiện lại trên lịch.',
            'Tiếp tục',
          )) {
        return;
      }
    }
    await _run(() async {
      if (asNote) {
        await _saveNote();
      } else {
        await saveAndSync(ref, (repo) {
          final service = CalendarService(repo);
          if (o == null) return service.create(values);
          return all!
              ? service.updateAll(o, values)
              : service.updateOne(o, values);
        });
        await ref.read(preferencesProvider).setString('calendar.color', color);
      }
    });
  }

  Future<void> _saveNote() => saveAndSync(ref, (repo) {
    final n = widget.note;
    var name = title.text.trim();
    if (name.isEmpty) name = content.text.trim().split('\n').first.trim();
    if (name.length > 200) name = name.substring(0, 200);
    // Keep the original moment unless the day itself was changed.
    final unchanged = n != null && wallDay(n.date('reminder_at')) == noteDay;
    final data = {
      'title': name,
      'content': content.text,
      'is_pinned': pinned,
      'reminder_at': unchanged
          ? n.data['reminder_at']
          : DateTime(
              noteDay.year,
              noteDay.month,
              noteDay.day,
            ).toUtc().toIso8601String(),
    };
    return repo.save(n?.patch(data) ?? repo.create(Entity.notes, data));
  });

  Future<void> _delete() async {
    final o = widget.event;
    var all = true;
    if (o != null && o.recurring) {
      final choice = await askRepeatScope(context, 'Xóa');
      if (choice == null) return;
      all = choice;
    } else if (!await confirmDelete(context)) {
      return;
    }
    await _run(
      () => saveAndSync(ref, (repo) {
        if (o == null) return repo.remove(widget.note!);
        final service = CalendarService(repo);
        return all ? service.deleteAll(o) : service.deleteOne(o);
      }),
    );
  }

  Future<void> _run(Future<void> Function() action) async {
    if (!mounted) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await action();
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      if (mounted) {
        setState(() {
          busy = false;
          error = userError(context, e);
        });
      }
    }
  }

  Future<bool> _confirm(String heading, String body, String action) async =>
      await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(heading),
          content: Text(body),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Quay lại'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(action),
            ),
          ],
        ),
      ) ??
      false;

  Future<void> _close() async {
    if (busy) return;
    if (_snapshot() != _initial &&
        !await _confirm(
          'Bỏ nội dung đang nhập?',
          'Những thay đổi chưa lưu sẽ mất.',
          'Bỏ',
        )) {
      return;
    }
    if (mounted) Navigator.of(context).pop();
  }

  Future<DateTime?> _pickDay(DateTime current) async {
    final d = await showDatePicker(
      context: context,
      initialDate: DateTime(current.year, current.month, current.day),
      firstDate: DateTime(1970),
      lastDate: DateTime(2100, 12, 31),
    );
    return d == null ? null : wallDay(d);
  }

  void _moveStart(DateTime value) => setState(() {
    final length = end.difference(start), old = start.weekday;
    start = value;
    end = value.add(length);
    if (weekdays.length == 1 && weekdays.contains(old)) weekdays = {};
    if (frequency == 'weekly') weekdays.add(start.weekday);
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _close();
      },
      child: CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.enter, control: true): _save,
        },
        child: Padding(
          padding: EdgeInsets.only(
            bottom: MediaQuery.viewInsetsOf(context).bottom,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 8, 12, 4),
                child: Row(
                  children: [
                    IconButton(
                      tooltip: 'Đóng',
                      onPressed: busy ? null : _close,
                      icon: const Icon(Icons.close_rounded),
                    ),
                    Expanded(
                      child: Center(
                        child: editing
                            ? Text(
                                asNote ? 'Sửa ghi chú' : 'Sửa sự kiện',
                                style: Theme.of(context).textTheme.titleMedium,
                              )
                            : SegmentedButton<bool>(
                                showSelectedIcon: false,
                                style: const ButtonStyle(
                                  visualDensity: VisualDensity.compact,
                                ),
                                segments: const [
                                  ButtonSegment(
                                    value: false,
                                    label: Text('Sự kiện'),
                                  ),
                                  ButtonSegment(
                                    value: true,
                                    label: Text('Ghi chú'),
                                  ),
                                ],
                                selected: {asNote},
                                onSelectionChanged: (v) => setState(() {
                                  asNote = v.first;
                                  error = null;
                                }),
                              ),
                      ),
                    ),
                    FilledButton(
                      onPressed: busy ? null : _save,
                      child: busy
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Text('Lưu'),
                    ),
                  ],
                ),
              ),
              Divider(height: 1, color: colors.borderSubtle),
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (error != null)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: Semantics(
                            liveRegion: true,
                            child: Text(
                              error!,
                              style: TextStyle(color: colors.expense),
                            ),
                          ),
                        ),
                      TextField(
                        controller: title,
                        autofocus: !editing,
                        textCapitalization: TextCapitalization.sentences,
                        textInputAction: asNote
                            ? TextInputAction.next
                            : TextInputAction.done,
                        onSubmitted: asNote ? null : (_) => _save(),
                        decoration: InputDecoration(
                          hintText: asNote
                              ? 'Tiêu đề ghi chú'
                              : 'Tiêu đề sự kiện',
                        ),
                      ),
                      const SizedBox(height: 8),
                      ...(asNote ? _noteFields(colors) : _eventFields(colors)),
                      if (editing)
                        Align(
                          alignment: Alignment.centerLeft,
                          child: TextButton.icon(
                            onPressed: busy ? null : _delete,
                            icon: Icon(
                              Icons.delete_outline,
                              color: colors.expense,
                            ),
                            label: Text(
                              asNote ? 'Xóa ghi chú' : 'Xóa sự kiện',
                              style: TextStyle(color: colors.expense),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _noteFields(AppThemeColors colors) => [
    TextField(
      controller: content,
      minLines: 6,
      maxLines: null,
      textCapitalization: TextCapitalization.sentences,
      decoration: const InputDecoration(hintText: 'Nội dung…'),
    ),
    const SizedBox(height: 8),
    Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        TextButton.icon(
          onPressed: () async {
            final d = await _pickDay(noteDay);
            if (d != null && mounted) setState(() => noteDay = d);
          },
          icon: const Icon(Icons.event_outlined, size: 18),
          label: Text(_dayLabel(noteDay)),
        ),
        FilterChip(
          avatar: const Icon(Icons.push_pin_outlined, size: 16),
          showCheckmark: false,
          label: const Text('Ghim'),
          selected: pinned,
          onSelected: (v) => setState(() => pinned = v),
        ),
      ],
    ),
  ];

  List<Widget> _eventFields(AppThemeColors colors) {
    // A half-typed time is not a mistake yet.
    final problem = typingTime ? null : _timeProblem();
    return [
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('Cả ngày'),
        value: allDay,
        onChanged: (v) => setState(() {
          allDay = v;
          startWrong = endWrong = typingTime = false;
          // Returning from all-day gives a usable one-hour slot.
          if (!v && start.hour == 0 && start.minute == 0) {
            start = wallDay(start).add(const Duration(hours: 9));
            end = wallDay(end).add(const Duration(hours: 10));
          }
        }),
      ),
      _when(
        'Bắt đầu',
        start,
        (d) => _moveStart(d.add(start.difference(wallDay(start)))),
        (t) {
          if (t != null) _moveStart(t);
          setState(() => startWrong = t == null);
        },
      ),
      _when(
        'Kết thúc',
        end,
        (d) => setState(() => end = d.add(end.difference(wallDay(end)))),
        (t) => setState(() {
          endWrong = t == null;
          if (t != null) end = t;
        }),
      ),
      if (problem != null)
        Text(problem, style: TextStyle(color: colors.expense, fontSize: 12)),
      const SizedBox(height: 8),
      Text('Màu', style: TextStyle(color: colors.textSecondary)),
      Wrap(
        children: [
          for (final e in eventColors.entries)
            IconButton(
              tooltip: e.value.$1,
              isSelected: color == e.key,
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints.tightFor(width: 42, height: 44),
              style: const ButtonStyle(
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              onPressed: () => setState(() => color = e.key),
              icon: Container(
                width: 26,
                height: 26,
                decoration: BoxDecoration(
                  color: Color(e.value.$2),
                  shape: BoxShape.circle,
                  border: color == e.key
                      ? Border.all(color: colors.textPrimary, width: 3)
                      : null,
                ),
              ),
            ),
        ],
      ),
      Row(
        children: [
          const Expanded(child: Text('Lặp lại')),
          DropdownButton<String>(
            value: frequency,
            underline: const SizedBox.shrink(),
            items: [
              for (final e in _frequencyNames.entries)
                DropdownMenuItem(value: e.key, child: Text(e.value)),
            ],
            onChanged: (v) => setState(() {
              frequency = v!;
              weekdays = frequency == 'weekly' ? {start.weekday} : {};
            }),
          ),
        ],
      ),
      if (frequency != 'none') ...[
        Row(
          children: [
            const Expanded(child: Text('Mỗi')),
            IconButton(
              tooltip: 'Giảm',
              onPressed: interval > 1 ? () => setState(() => interval--) : null,
              icon: const Icon(Icons.remove),
            ),
            Text('$interval'),
            IconButton(
              tooltip: 'Tăng',
              onPressed: interval < 999
                  ? () => setState(() => interval++)
                  : null,
              icon: const Icon(Icons.add),
            ),
            Text(_frequencyUnits[frequency]!),
          ],
        ),
        if (frequency == 'weekly')
          Wrap(
            spacing: 4,
            children: [
              for (var i = 1; i <= 7; i++)
                FilterChip(
                  label: Text(_weekdayNames[i - 1]),
                  showCheckmark: false,
                  visualDensity: VisualDensity.compact,
                  selected: weekdays.contains(i),
                  // The event's own weekday always stays in the rule.
                  onSelected: i == start.weekday
                      ? null
                      : (v) => setState(
                          () => v ? weekdays.add(i) : weekdays.remove(i),
                        ),
                ),
            ],
          ),
        Row(
          children: [
            const Expanded(child: Text('Đến')),
            TextButton(
              onPressed: () async {
                final d = await _pickDay(until ?? addDays(start, 30));
                if (d != null && mounted) setState(() => until = d);
              },
              child: Text(until == null ? 'Không kết thúc' : _dayLabel(until!)),
            ),
            if (until != null)
              IconButton(
                tooltip: 'Không kết thúc',
                onPressed: () => setState(() => until = null),
                icon: const Icon(Icons.clear, size: 18),
              ),
          ],
        ),
      ],
      if (showNote)
        TextField(
          controller: eventNote,
          minLines: 2,
          maxLines: 6,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(hintText: 'Ghi chú'),
        )
      else
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: () => setState(() => showNote = true),
            icon: const Icon(Icons.add, size: 18),
            label: const Text('Thêm ghi chú'),
          ),
        ),
    ];
  }

  Widget _when(
    String label,
    DateTime value,
    ValueChanged<DateTime> onDay,
    ValueChanged<DateTime?> onTime,
  ) => Row(
    children: [
      SizedBox(width: 76, child: Text(label)),
      const Spacer(),
      Flexible(
        flex: 4,
        child: TextButton(
          onPressed: () async {
            final d = await _pickDay(value);
            if (d != null && mounted) onDay(d);
          },
          child: Text(_dayLabel(value)),
        ),
      ),
      if (!allDay)
        _TimeField(
          key: ValueKey(label),
          label: 'Giờ ${label.toLowerCase()}',
          value: value,
          onChanged: onTime,
          onTyping: (v) {
            if (mounted) setState(() => typingTime = v);
          },
        ),
    ],
  );
}

/// A typed 24-hour time.
class _TimeField extends StatefulWidget {
  final String label;
  final DateTime value;

  /// Receives null while the text is not a time.
  final ValueChanged<DateTime?> onChanged;
  final ValueChanged<bool> onTyping;
  const _TimeField({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
    required this.onTyping,
  });
  @override
  State<_TimeField> createState() => _TimeFieldState();
}

class _TimeFieldState extends State<_TimeField> {
  late final text = TextEditingController(text: formatTime(widget.value));
  final focus = FocusNode();

  @override
  void initState() {
    super.initState();
    focus.addListener(() {
      if (focus.hasFocus) {
        text.selection = TextSelection(
          baseOffset: 0,
          extentOffset: text.text.length,
        );
      } else {
        _showValue();
      }
      widget.onTyping(focus.hasFocus);
    });
  }

  @override
  void didUpdateWidget(_TimeField old) {
    super.didUpdateWidget(old);
    if (!focus.hasFocus) _showValue();
  }

  /// Wrong text stays visible so it can be corrected.
  void _showValue() {
    final shown = formatTime(widget.value);
    if (parseTime(text.text) != null && text.text != shown) text.text = shown;
  }

  @override
  void dispose() {
    focus.dispose();
    text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Semantics(
    label: widget.label,
    child: SizedBox(
      width: MediaQuery.textScalerOf(context).scale(48) + 24,
      child: TextField(
        controller: text,
        focusNode: focus,
        textAlign: TextAlign.center,
        keyboardType: TextInputType.datetime,
        textInputAction: TextInputAction.done,
        inputFormatters: [LengthLimitingTextInputFormatter(5)],
        decoration: const InputDecoration(
          hintText: '19:30',
          isDense: true,
          contentPadding: EdgeInsets.symmetric(horizontal: 8, vertical: 12),
        ),
        onChanged: (v) {
          final time = parseTime(v);
          widget.onChanged(
            time == null ? null : wallDay(widget.value).add(time),
          );
        },
      ),
    ),
  );
}

/// True for the series, false for this occurrence, null when cancelled.
Future<bool?> askRepeatScope(
  BuildContext context,
  String heading, {
  bool canAll = true,
}) => showDialog<bool>(
  context: context,
  builder: (context) => SimpleDialog(
    title: Text(heading),
    children: [
      for (final (all, text) in [
        (false, 'Chỉ lần này'),
        if (canAll) (true, 'Tất cả các lần'),
      ])
        SimpleDialogOption(
          onPressed: () => Navigator.pop(context, all),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Text(text),
          ),
        ),
      if (!canAll)
        const Padding(
          padding: EdgeInsets.fromLTRB(24, 4, 24, 8),
          child: Text('Cả chuỗi lặp không dời sang ngày này được.'),
        ),
    ],
  ),
);
