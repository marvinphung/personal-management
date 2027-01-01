import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../app/providers.dart';
import '../bank_import/bank_draft_repository.dart';
import '../../app/theme.dart';
import '../../core/database/record.dart';
import 'calendar_entry_form.dart';
import 'calendar_models.dart';
import 'calendar_providers.dart';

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
          ),
          _WeekdayRow(),
          const SizedBox(height: 4),
          Expanded(
            flex: 62,
            child: _MonthGrid(
              month: month,
              today: _dayOnly(DateTime.now()),
              eventsByDay: events,
              selectedDay: _selectedDay,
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

  const _MonthHeader({
    required this.month,
    required this.onPrev,
    required this.onNext,
    required this.onToday,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      child: Row(
        children: [
          IconButton(
            icon: Icon(Icons.chevron_left_rounded, color: colors.textSecondary),
            onPressed: onPrev,
            tooltip: 'Tháng trước',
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
          IconButton(
            icon: Icon(
              Icons.chevron_right_rounded,
              color: colors.textSecondary,
            ),
            onPressed: onNext,
            tooltip: 'Tháng sau',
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
  final DateTime selectedDay;
  final ValueChanged<DateTime> onDayTap, onDayLongPress;

  const _MonthGrid({
    required this.month,
    required this.today,
    required this.eventsByDay,
    required this.selectedDay,
    required this.onDayTap,
    required this.onDayLongPress,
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
          return _DayCell(
            day: day,
            events: events,
            isToday: isToday,
            isSelected: isSelected,
            onTap: () => onDayTap(day),
            onLongPress: () => onDayLongPress(day),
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
  final bool isToday;
  final bool isSelected;
  final VoidCallback onTap, onLongPress;

  const _DayCell({
    required this.day,
    required this.events,
    required this.isToday,
    required this.isSelected,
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
        // A timed label needs two short lines; an all-day title needs one.
        final line = MediaQuery.textScalerOf(context).scale(9) * 1.2;
        var room = constraints.maxHeight - 34;
        final visibleEvents = <CalendarOccurrence>[];
        for (final e in events) {
          final reserve = visibleEvents.length + 1 < count ? line + 2 : 0;
          final height = line * (e.allDay ? 1 : 2) + 3;
          if (room - height < reserve) break;
          room -= height;
          visibleEvents.add(e);
        }
        final overflow = count - visibleEvents.length;
        return GestureDetector(
          onTap: onTap,
          onLongPress: onLongPress,
          behavior: HitTestBehavior.opaque,
          child: Container(
            margin: const EdgeInsets.all(1.5),
            decoration: BoxDecoration(
              color: shading,
              borderRadius: BorderRadius.circular(8),
              border: isSelected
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
                // Event chips
                for (final e in visibleEvents) _EventChip(event: e),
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

class _EventChip extends StatelessWidget {
  final CalendarOccurrence event;
  const _EventChip({required this.event});

  @override
  Widget build(BuildContext context) {
    final chipColor = Color(event.color);
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.symmetric(vertical: 0.5),
      padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 0.5),
      decoration: BoxDecoration(
        color: chipColor,
        borderRadius: BorderRadius.circular(3),
      ),
      child: Text(
        event.label,
        maxLines: event.allDay ? 1 : 2,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: 9,
          height: 1.2,
          color: _readableForeground(chipColor, Colors.white),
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
                        leading: Icon(
                          n.flag('is_pinned')
                              ? Icons.push_pin
                              : Icons.notes_rounded,
                          size: 16,
                          color: colors.primaryAccent,
                        ),
                        text: n.text('title'),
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
  final Widget leading;
  final String text;
  final VoidCallback onTap;
  const _DayItem({
    required this.leading,
    required this.text,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) => InkWell(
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
                style: const TextStyle(fontSize: 13),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
