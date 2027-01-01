import '../../core/database/record.dart';

/// Calendar values are wall-clock times without a zone. They are carried in UTC
/// DateTimes only so date arithmetic never meets a daylight-saving jump.
DateTime parseWall(String value) =>
    DateTime.parse('${value.substring(0, 19)}Z');
String formatWall(DateTime value) =>
    '${formatDay(value)}T${_two(value.hour)}:${_two(value.minute)}:${_two(value.second)}';
String formatDay(DateTime value) =>
    '${value.year.toString().padLeft(4, '0')}-${_two(value.month)}-${_two(value.day)}';
String formatTime(DateTime value) =>
    '${_two(value.hour)}:${_two(value.minute)}';
String _two(int value) => value.toString().padLeft(2, '0');

/// Re-labels a local or wall DateTime as a wall value with the same clock reading.
DateTime toWall(DateTime v) =>
    DateTime.utc(v.year, v.month, v.day, v.hour, v.minute, v.second);
DateTime wallDay(DateTime v) => DateTime.utc(v.year, v.month, v.day);
DateTime addDays(DateTime v, int days) => v.add(Duration(days: days));

const repeatFrequencies = ['none', 'daily', 'weekly', 'monthly', 'yearly'];

/// Shared with the web client; labels are Vietnamese, keys are stored.
const eventColors = <String, (String, int)>{
  'teal': ('Xanh ngọc', 0xFF00796B),
  'blue': ('Xanh dương', 0xFF1565C0),
  'green': ('Xanh lá', 0xFF2E7D32),
  'yellow': ('Vàng', 0xFFF9C74F),
  'orange': ('Cam', 0xFFF4A261),
  'red': ('Đỏ', 0xFFC62828),
  'purple': ('Tím', 0xFF6A1B9A),
  'gray': ('Xám', 0xFF546E7A),
};
int eventColorValue(String key) =>
    (eventColors[key] ?? eventColors['teal']!).$2;

class CalendarOccurrence {
  final Record event;
  final DateTime start, end;
  const CalendarOccurrence(this.event, this.start, this.end);
  bool get allDay => event.flag('all_day');
  String get title => event.text('title');
  int get color => eventColorValue(event.text('color'));
  bool get recurring => event.text('repeat_freq') != 'none';
  String get label =>
      allDay ? title : '$title (${formatTime(start)} - ${formatTime(end)})';
}

/// Occurrences overlapping the half-open wall-time window [from, to).
List<CalendarOccurrence> expandEvent(Record event, DateTime from, DateTime to) {
  final start = parseWall(event.text('starts_at'));
  final duration = parseWall(event.text('ends_at')).difference(start);
  final freq = event.text('repeat_freq');
  final interval = event.data['repeat_interval'] as int? ?? 1;
  final until = event.data['repeat_until'] == null
      ? null
      : DateTime.parse('${event.text('repeat_until')}T00:00:00Z');
  final excluded = {...?(event.data['excluded_dates'] as List?)};
  final first = wallDay(start), clock = start.difference(wallDay(start));
  final result = <CalendarOccurrence>[];

  void add(DateTime day) {
    if (day.isBefore(first)) return;
    if (freq != 'none') {
      if (until != null && day.isAfter(until)) return;
      if (excluded.contains(formatDay(day))) return;
    }
    final a = day.add(clock), b = a.add(duration);
    if (!a.isBefore(to)) return;
    if (b.isAfter(from) || (b == a && !a.isBefore(from))) {
      result.add(CalendarOccurrence(event, a, b));
    }
  }

  // Nothing starting before this day can still reach the window.
  final earliest = wallDay(from.subtract(duration));
  int skip(int distance, int step) => distance <= 0 ? 0 : distance ~/ step;
  switch (freq) {
    case 'daily':
      var k = skip(earliest.difference(first).inDays, interval);
      for (; ; k++) {
        final day = addDays(first, k * interval);
        if (!day.isBefore(to)) break;
        add(day);
      }
    case 'weekly':
      final weekdays =
          (event.data['repeat_weekdays'] as List? ?? const [])
              .cast<int>()
              .toList()
            ..sort();
      final monday = addDays(first, 1 - first.weekday);
      var k = skip(earliest.difference(monday).inDays, 7 * interval);
      for (; ; k++) {
        final week = addDays(monday, 7 * interval * k);
        if (!week.isBefore(to)) break;
        for (final weekday in weekdays) {
          add(addDays(week, weekday - 1));
        }
      }
    case 'monthly' || 'yearly':
      final step = freq == 'yearly' ? 12 * interval : interval;
      final months =
          (earliest.year - first.year) * 12 + earliest.month - first.month;
      var k = skip(months, step);
      for (; ; k++) {
        final month = DateTime.utc(first.year, first.month + k * step);
        if (!month.isBefore(to)) break;
        final day = DateTime.utc(month.year, month.month, first.day);
        // Months without this day are skipped instead of spilling over.
        if (day.month == month.month) add(day);
      }
    default:
      add(first);
  }
  return result;
}

/// Groups occurrences by every day they touch. Ending at midnight does not
/// claim the following day. All-day entries come first, then by start time.
Map<DateTime, List<CalendarOccurrence>> groupByDay(
  Iterable<Record> events,
  DateTime from,
  DateTime to,
) {
  final result = <DateTime, List<CalendarOccurrence>>{};
  for (final event in events) {
    for (final o in expandEvent(event, from, to)) {
      var day = wallDay(o.start);
      if (day.isBefore(from)) day = wallDay(from);
      do {
        (result[day] ??= []).add(o);
        day = addDays(day, 1);
      } while (day.isBefore(o.end) && day.isBefore(to));
    }
  }
  for (final list in result.values) {
    list.sort((a, b) {
      if (a.allDay != b.allDay) return a.allDay ? -1 : 1;
      final byStart = a.start.compareTo(b.start);
      return byStart != 0 ? byStart : a.title.compareTo(b.title);
    });
  }
  return result;
}

/// Notes placed on a day through reminder_at; pinned first, then creation order.
List<Record> notesOn(Iterable<Record> notes, DateTime day) =>
    notes
        .where(
          (n) =>
              n.data['reminder_at'] != null &&
              wallDay(n.date('reminder_at')) == wallDay(day),
        )
        .toList()
      ..sort((a, b) {
        if (a.flag('is_pinned') != b.flag('is_pinned')) {
          return a.flag('is_pinned') ? -1 : 1;
        }
        return a.date('created_at').compareTo(b.date('created_at'));
      });

/// Reads a typed 24-hour time such as 19:30, 1930, 19h30 or 19 as the time since
/// midnight; null when it is not one.
Duration? parseTime(String text) {
  final value = text.trim();
  final m = RegExp(
    r'^(\d{1,2})(?:[:.hg](\d{2})?|(\d{2}))?$',
    caseSensitive: false,
  ).firstMatch(value);
  if (m == null || value.endsWith(':') || value.endsWith('.')) return null;
  final hours = int.parse(m[1]!), minutes = int.parse(m[2] ?? m[3] ?? '0');
  return hours < 24 && minutes < 60
      ? Duration(hours: hours, minutes: minutes)
      : null;
}
