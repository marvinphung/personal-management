import 'dart:async';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../app/providers.dart';
import '../bank_import/bank_draft_repository.dart';
import '../../app/theme.dart';
import '../../core/database/record.dart';
import '../../app/widgets.dart';
import 'calendar_entry_form.dart';
import 'calendar_models.dart';
import 'calendar_providers.dart';
import 'calendar_service.dart';

// ---------------------------------------------------------------------------
// Helpers
// ---------------------------------------------------------------------------

/// Day-only DateTime (no time component).
DateTime _dayOnly(DateTime dt) => DateTime(dt.year, dt.month, dt.day);

/// Returns the event-count shading color for a day cell per Data Contract:
/// 0: transparent
/// 1-2: 0.15 alpha
/// 3-5: 0.40 alpha
/// 6+: 0.70 alpha
Color _shadingColor(BuildContext context, int count) {
  final primary = Theme.of(context).colorScheme.primary;
  if (count == 0) return Colors.transparent;
  if (count <= 2) return primary.withValues(alpha: 0.15);
  if (count <= 5) return primary.withValues(alpha: 0.40);
  return primary.withValues(alpha: 0.70);
}

// Preserve calendar colors while keeping small labels readable on dense cells.
Color _readableForeground(Color background, Color preferred) {
  final bg = background.computeLuminance();
  final fg = preferred.computeLuminance();
  final ratio = ((bg > fg ? bg : fg) + 0.05) / ((bg > fg ? fg : bg) + 0.05);
  if (ratio >= 4.5) return preferred;
  final whiteRatio = 1.05 / (bg + 0.05);
  final blackRatio = (bg + 0.05) / 0.05;
  return whiteRatio >= blackRatio ? Colors.white : Colors.black;
}

/// Pinned notes are red everywhere on the calendar.
final _pinnedColor = Color(eventColorValue('red'));

/// Vietnamese day-of-week header labels (Monday first).
const _viWeekHeaders = ['T2', 'T3', 'T4', 'T5', 'T6', 'T7', 'CN'];

/// Vietnamese month title.
String _monthTitle(DateTime month) {
  final f = DateFormat('MMMM yyyy', 'vi');
  return f.format(month);
}

// ---------------------------------------------------------------------------
// Calendar screen
// ---------------------------------------------------------------------------

class CalendarScreen extends ConsumerStatefulWidget {
  final DateTime? initialDate;
  const CalendarScreen({super.key, this.initialDate});

  @override
  ConsumerState<CalendarScreen> createState() => _CalendarScreenState();
}

class _CalendarScreenState extends ConsumerState<CalendarScreen> {
  late DateTime _selectedDay = _dayOnly(widget.initialDate ?? DateTime.now());

  void _showMonth(DateTime day) =>
      ref.read(selectedMonthCalendarProvider.notifier).state = DateTime(
        day.year,
        day.month,
      );

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _showMonth(_selectedDay);
    });
  }

  @override
  void didUpdateWidget(CalendarScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    final date = widget.initialDate;
    if (date != null && date != oldWidget.initialDate) {
      _selectedDay = _dayOnly(date);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _showMonth(date);
      });
    }
  }

  void _move(int months) {
    final m = ref.read(selectedMonthCalendarProvider);
    final month = DateTime(m.year, m.month + months);
    final today = _dayOnly(DateTime.now());
    _showMonth(month);
    setState(
      () =>
          _selectedDay = today.year == month.year && today.month == month.month
          ? today
          : month,
    );
  }

  Future<void> _drop(_Dragged item, DateTime day) async {
    final days = wallDay(day).difference(wallDay(item.day)).inDays;
    if (days == 0) return;
    final event = item.event;
    bool? all = true;
    if (event != null && event.recurring) {
      all = await askRepeatScope(
        context,
        'Chuyển sang ${DateFormat('EEEE, d/M', 'vi').format(day)}',
        canAll: CalendarService.canMoveAll(event, days),
      );
      if (all == null || !mounted) return;
    }
    try {
      await saveAndSync(ref, (repo) {
        final service = CalendarService(repo);
        if (event == null) return service.moveNote(item.note!, day);
        return all!
            ? service.moveAll(event, days)
            : service.moveOne(event, days);
      });
      if (!mounted) return;
      setState(() => _selectedDay = day);
      _showMonth(day);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(userError(context, e))));
    }
  }

  void _turn(int months) {
    final m = ref.read(selectedMonthCalendarProvider);
    _showMonth(DateTime(m.year, m.month + months));
  }

  void _goToday() {
    setState(() => _selectedDay = _dayOnly(DateTime.now()));
    _showMonth(_selectedDay);
  }

  @override
  Widget build(BuildContext context) {
    final days = ref.watch(calendarDaysProvider);
    final notes = ref.watch(recordsProvider(Entity.notes));
    final month = ref.watch(selectedMonthCalendarProvider);
    final colors = context.colors;
    final events = days.value ?? const {};
    return Scaffold(
      appBar: AppBar(
        title: const Text('Lịch'),
        actions: [
          if (BankDraftRepository.supported)
            IconButton(
              tooltip: 'Nhập từ Google',
              icon: const Icon(Icons.download_outlined),
              onPressed: () => context.push('/calendar/import'),
            ),
        ],
      ),
      body: Column(
        children: [
          if (days.hasError || notes.hasError)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'Không thể đọc lịch trên máy.',
                      style: TextStyle(color: colors.expense),
                    ),
                  ),
                  TextButton(
                    onPressed: () {
                      ref.invalidate(recordsProvider(Entity.calendarEvents));
                      ref.invalidate(recordsProvider(Entity.notes));
                    },
                    child: const Text('Thử lại'),
                  ),
                ],
              ),
            ),
          _MonthHeader(
            month: month,
            onPrev: () => _move(-1),
            onNext: () => _move(1),
            onToday: _goToday,
            onTurn: _turn,
          ),
          _WeekdayRow(),
          const SizedBox(height: 4),
          Expanded(
            flex: 62,
            child: _MonthGrid(
              month: month,
              today: _dayOnly(DateTime.now()),
              eventsByDay: events,
              pinnedNotes: [
                for (final n in notes.value ?? const <Record>[])
                  if (n.flag('is_pinned')) n,
              ],
              selectedDay: _selectedDay,
              onDrop: _drop,
              onDayTap: (day) => setState(() => _selectedDay = day),
              onDayLongPress: (day) {
                setState(() => _selectedDay = day);
                showCalendarEntryForm(context, day: day);
              },
            ),
          ),
          Divider(height: 1, thickness: 1, color: colors.borderSubtle),
          Expanded(
            flex: 38,
            child: _DayDetailPanel(
              selectedDay: _selectedDay,
              events: events[wallDay(_selectedDay)] ?? const [],
              notes: notesOn(notes.value ?? const [], _selectedDay),
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Month header
// ---------------------------------------------------------------------------

class _MonthHeader extends StatelessWidget {
  final DateTime month;
  final VoidCallback onPrev;
  final VoidCallback onNext;
  final VoidCallback onToday;

  /// Changes the month while an item is held over an arrow.
  final ValueChanged<int> onTurn;

  const _MonthHeader({
    required this.month,
    required this.onPrev,
    required this.onNext,
    required this.onToday,
    required this.onTurn,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      child: Row(
        children: [
          _TurnTarget(
            onTurn: () => onTurn(-1),
            child: IconButton(
              icon: Icon(
                Icons.chevron_left_rounded,
                color: colors.textSecondary,
              ),
              onPressed: onPrev,
              tooltip: 'Tháng trước',
            ),
          ),
          Expanded(
            child: Text(
              _monthTitle(month),
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: colors.textPrimary,
              ),
              textAlign: TextAlign.center,
            ),
          ),
          _TurnTarget(
            onTurn: () => onTurn(1),
            child: IconButton(
              icon: Icon(
                Icons.chevron_right_rounded,
                color: colors.textSecondary,
              ),
              onPressed: onNext,
              tooltip: 'Tháng sau',
            ),
          ),
          ActionChip(
            label: const Text('Hôm nay'),
            avatar: Icon(
              Icons.today_rounded,
              size: 14,
              color: colors.primaryAccent,
            ),
            onPressed: onToday,
            visualDensity: VisualDensity.compact,
            side: BorderSide(color: colors.borderSubtle),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Weekday row (Mon–Sun, Vietnamese)
// ---------------------------------------------------------------------------

class _WeekdayRow extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
      child: Row(
        children: _viWeekHeaders
            .map(
              (h) => Expanded(
                child: Center(
                  child: Text(
                    h,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: h == 'CN' ? colors.expense : colors.textMuted,
                    ),
                  ),
                ),
              ),
            )
            .toList(),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Month grid
// ---------------------------------------------------------------------------

class _MonthGrid extends StatelessWidget {
  final DateTime month;
  final DateTime today;
  final Map<DateTime, List<CalendarOccurrence>> eventsByDay;
  final List<Record> pinnedNotes;
  final DateTime selectedDay;
  final ValueChanged<DateTime> onDayTap, onDayLongPress;
  final void Function(_Dragged item, DateTime day) onDrop;

  const _MonthGrid({
    required this.month,
    required this.today,
    required this.eventsByDay,
    required this.pinnedNotes,
    required this.selectedDay,
    required this.onDayTap,
    required this.onDayLongPress,
    required this.onDrop,
  });

  @override
  Widget build(BuildContext context) {
    final firstOfMonth = DateTime(month.year, month.month, 1);
    final startOffset = (firstOfMonth.weekday - 1) % 7;
    final daysInMonth = DateTime(month.year, month.month + 1, 0).day;
    // Only the weeks in use, so each day gets as much room as possible.
    final rows = ((startOffset + daysInMonth) / 7).ceil();

    return LayoutBuilder(
      builder: (context, constraints) => GridView.builder(
        physics: const NeverScrollableScrollPhysics(),
        padding: const EdgeInsets.symmetric(horizontal: 4),
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 7,
          mainAxisExtent: constraints.maxHeight / rows,
        ),
        itemCount: rows * 7,
        itemBuilder: (context, index) {
          final dayIndex = index - startOffset + 1;
          if (dayIndex < 1 || dayIndex > daysInMonth) {
            return const SizedBox.shrink();
          }
          final day = DateTime(month.year, month.month, dayIndex);
          final events = eventsByDay[wallDay(day)] ?? const [];
          final isToday = day == today;
          final isSelected = day == selectedDay;
          return DragTarget<_Dragged>(
            onAcceptWithDetails: (d) => onDrop(d.data, day),
            builder: (context, held, _) => _DayCell(
              day: day,
              events: events,
              pinnedNotes: notesOn(pinnedNotes, day),
              isToday: isToday,
              isSelected: isSelected,
              isTarget: held.isNotEmpty,
              onTap: () => onDayTap(day),
              onLongPress: () => onDayLongPress(day),
            ),
          );
        },
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Day cell
// ---------------------------------------------------------------------------

class _DayCell extends StatelessWidget {
  final DateTime day;
  final List<CalendarOccurrence> events;
  final List<Record> pinnedNotes;
  final bool isToday;
  final bool isSelected;
  final bool isTarget;
  final VoidCallback onTap, onLongPress;

  const _DayCell({
    required this.day,
    required this.events,
    required this.pinnedNotes,
    required this.isToday,
    required this.isSelected,
    required this.isTarget,
    required this.onTap,
    required this.onLongPress,
  });

  @override
  Widget build(BuildContext context) {
    final count = events.length;
    final shading = _shadingColor(context, count);
    final cellBackground = Color.alphaBlend(
      shading,
      Theme.of(context).scaffoldBackgroundColor,
    );
    final primary = Theme.of(context).colorScheme.primary;
    final onPrimary = Theme.of(context).colorScheme.onPrimary;
    final colorScheme = Theme.of(context).colorScheme;
    final colors = context.colors;

    return LayoutBuilder(
      builder: (context, constraints) {
        // A timed label or a note needs two short lines; an all-day title needs one.
        final line = MediaQuery.textScalerOf(context).scale(9) * 1.2;
        var room = constraints.maxHeight - 34;
        final items = [
          for (final n in pinnedNotes) _Dragged(day, note: n),
          for (final e in events) _Dragged(day, event: e),
        ];
        final visible = <_Dragged>[];
        for (final item in items) {
          final reserve = visible.length + 1 < items.length ? line + 2 : 0;
          final height = line * (item.event?.allDay ?? false ? 1 : 2) + 3;
          if (room - height < reserve) break;
          room -= height;
          visible.add(item);
        }
        final overflow = items.length - visible.length;
        return GestureDetector(
          onTap: onTap,
          onLongPress: onLongPress,
          behavior: HitTestBehavior.opaque,
          child: Container(
            margin: const EdgeInsets.all(1.5),
            decoration: BoxDecoration(
              color: isTarget ? primary.withValues(alpha: 0.3) : shading,
              borderRadius: BorderRadius.circular(8),
              border: isSelected || isTarget
                  ? Border.all(color: primary, width: 2)
                  : Border.all(
                      color: colors.borderSubtle.withValues(alpha: 0.5),
                    ),
            ),
            padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 2),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                // Date number with Today indicator
                Container(
                  width: 24,
                  height: 24,
                  decoration: isToday
                      ? BoxDecoration(color: primary, shape: BoxShape.circle)
                      : null,
                  child: Center(
                    child: Text(
                      '${day.day}',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: isToday
                            ? FontWeight.bold
                            : (count > 0 ? FontWeight.w600 : FontWeight.normal),
                        color: isToday
                            ? onPrimary
                            : _readableForeground(
                                cellBackground,
                                day.weekday == DateTime.sunday
                                    ? colors.expense
                                    : colors.textPrimary,
                              ),
                      ),
                    ),
                  ),
                ),
                // Pinned notes, then events
                for (final item in visible)
                  _Movable(
                    key: item.key,
                    item: item,
                    child: _EntryChip(item: item),
                  ),
                if (overflow > 0)
                  Text(
                    '+$overflow',
                    style: TextStyle(
                      fontSize: 9,
                      color: _readableForeground(
                        cellBackground,
                        colorScheme.secondary,
                      ),
                      fontWeight: FontWeight.w700,
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _EntryChip extends StatelessWidget {
  final _Dragged item;
  const _EntryChip({required this.item});

  @override
  Widget build(BuildContext context) {
    final event = item.event;
    final chipColor = item.color(context);
    final foreground = _readableForeground(chipColor, Colors.white);
    const fontSize = 9.0;
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.symmetric(vertical: 0.5),
      padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 0.5),
      decoration: BoxDecoration(
        color: chipColor,
        borderRadius: BorderRadius.circular(3),
      ),
      child: Text.rich(
        TextSpan(
          children: [
            if (event == null)
              WidgetSpan(
                alignment: PlaceholderAlignment.middle,
                child: Icon(
                  Icons.push_pin,
                  size: fontSize,
                  color: foreground,
                  semanticLabel: 'Ghi chú ghim',
                ),
              ),
            TextSpan(text: event?.label ?? item.note!.text('title')),
          ],
        ),
        maxLines: event?.allDay ?? false ? 1 : 2,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: fontSize,
          height: 1.2,
          color: foreground,
          fontWeight: FontWeight.w500,
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Day detail panel
// ---------------------------------------------------------------------------

class _DayDetailPanel extends StatelessWidget {
  final DateTime selectedDay;
  final List<CalendarOccurrence> events;
  final List<Record> notes;

  const _DayDetailPanel({
    required this.selectedDay,
    required this.events,
    required this.notes,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: Text(
            DateFormat('EEEE, d/M', 'vi').format(selectedDay),
            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
          ),
        ),
        Expanded(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: _DayColumn(
                  title: 'Sự kiện',
                  addTooltip: 'Thêm sự kiện',
                  empty: 'Không có sự kiện',
                  onAdd: () => showCalendarEntryForm(context, day: selectedDay),
                  children: [
                    for (final e in events)
                      _DayItem(
                        item: _Dragged(selectedDay, event: e),
                        leading: Container(
                          width: 4,
                          height: 18,
                          decoration: BoxDecoration(
                            color: Color(e.color),
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                        text: e.label,
                        onTap: () => showCalendarEntryForm(
                          context,
                          day: selectedDay,
                          event: e,
                        ),
                      ),
                  ],
                ),
              ),
              VerticalDivider(width: 1, color: colors.borderSubtle),
              Expanded(
                child: _DayColumn(
                  title: 'Ghi chú',
                  addTooltip: 'Thêm ghi chú',
                  empty: 'Không có ghi chú',
                  onAdd: () => showCalendarEntryForm(
                    context,
                    day: selectedDay,
                    asNote: true,
                  ),
                  children: [
                    for (final n in notes)
                      _DayItem(
                        item: _Dragged(selectedDay, note: n),
                        leading: Icon(
                          n.flag('is_pinned')
                              ? Icons.push_pin
                              : Icons.notes_rounded,
                          size: 16,
                          color: n.flag('is_pinned')
                              ? colors.expense
                              : colors.primaryAccent,
                        ),
                        text: n.text('title'),
                        color: n.flag('is_pinned') ? colors.expense : null,
                        onTap: () => showCalendarEntryForm(
                          context,
                          day: selectedDay,
                          note: n,
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _DayColumn extends StatelessWidget {
  final String title, addTooltip, empty;
  final VoidCallback onAdd;
  final List<Widget> children;
  const _DayColumn({
    required this.title,
    required this.addTooltip,
    required this.empty,
    required this.onAdd,
    required this.children,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 16),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: colors.textSecondary,
                  ),
                ),
              ),
              IconButton(
                tooltip: addTooltip,
                onPressed: onAdd,
                icon: const Icon(Icons.add_rounded),
                color: colors.primaryAccent,
              ),
            ],
          ),
        ),
        Expanded(
          child: children.isEmpty
              ? Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Text(
                    empty,
                    style: TextStyle(fontSize: 12, color: colors.textMuted),
                  ),
                )
              : ListView(padding: EdgeInsets.zero, children: children),
        ),
      ],
    );
  }
}

class _DayItem extends StatelessWidget {
  final _Dragged item;
  final Widget leading;
  final String text;
  final Color? color;
  final VoidCallback onTap;
  const _DayItem({
    required this.item,
    required this.leading,
    required this.text,
    this.color,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) => _Movable(
    key: item.key,
    item: item,
    child: InkWell(
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 44),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
          child: Row(
            children: [
              SizedBox(width: 20, child: Center(child: leading)),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  text,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 13, color: color),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

// ---------------------------------------------------------------------------
// Moving an entry to another day
// ---------------------------------------------------------------------------

/// An event or a note picked up from [day].
class _Dragged {
  final DateTime day;
  final CalendarOccurrence? event;
  final Record? note;
  const _Dragged(this.day, {this.event, this.note});

  Key get key => ValueKey((event?.event.id ?? note!.id, event?.start));
  Color color(BuildContext context) => event != null
      ? Color(event!.color)
      : note!.flag('is_pinned')
      ? _pinnedColor
      : Theme.of(context).colorScheme.primary;
}

class _Movable extends StatelessWidget {
  final _Dragged item;
  final Widget child;
  const _Movable({super.key, required this.item, required this.child});

  @override
  Widget build(BuildContext context) {
    final event = item.event;
    final color = item.color(context);
    return LongPressDraggable<_Dragged>(
      data: item,
      // Shorter than a cell's own long press, which creates an event.
      delay: const Duration(milliseconds: 350),
      dragAnchorStrategy: pointerDragAnchorStrategy,
      // Above the finger, so the day underneath stays visible.
      feedback: FractionalTranslation(
        translation: const Offset(-0.5, -1.5),
        child: Material(
          color: color,
          elevation: 6,
          borderRadius: BorderRadius.circular(8),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 200),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              child: Text(
                event?.title ?? item.note!.text('title'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13,
                  color: _readableForeground(color, Colors.white),
                ),
              ),
            ),
          ),
        ),
      ),
      childWhenDragging: Opacity(opacity: 0.4, child: child),
      child: child,
    );
  }
}

/// Holding an item here keeps turning the month.
class _TurnTarget extends StatefulWidget {
  final VoidCallback onTurn;
  final Widget child;
  const _TurnTarget({required this.onTurn, required this.child});
  @override
  State<_TurnTarget> createState() => _TurnTargetState();
}

class _TurnTargetState extends State<_TurnTarget> {
  Timer? timer;

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => DragTarget<_Dragged>(
    onWillAcceptWithDetails: (_) {
      timer?.cancel();
      timer = Timer.periodic(
        const Duration(milliseconds: 700),
        (_) => widget.onTurn(),
      );
      return true;
    },
    onLeave: (_) => timer?.cancel(),
    onAcceptWithDetails: (_) => timer?.cancel(),
    builder: (context, held, _) => DecoratedBox(
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: held.isEmpty
            ? null
            : Theme.of(context).colorScheme.primary.withValues(alpha: 0.3),
      ),
      child: widget.child,
    ),
  );
}
