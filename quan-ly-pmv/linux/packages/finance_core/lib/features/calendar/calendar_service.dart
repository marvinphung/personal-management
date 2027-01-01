import '../../core/database/finance_repository.dart';
import '../../core/database/record.dart';
import 'calendar_models.dart';

const _rule = ['repeat_freq', 'repeat_interval', 'repeat_weekdays'];

class CalendarService {
  final FinanceRepository repository;
  CalendarService(this.repository);

  /// True when saving [values] to the whole series invalidates skipped dates.
  static bool resetsExclusions(
    CalendarOccurrence occurrence,
    Map<String, dynamic> values,
  ) {
    final event = occurrence.event;
    return (event.data['excluded_dates'] as List? ?? const []).isNotEmpty &&
        (wallDay(parseWall(values['starts_at'])) != wallDay(occurrence.start) ||
            ruleChanged(event, values));
  }

  static bool ruleChanged(Record event, Map<String, dynamic> values) =>
      _rule.any((k) => '${event.data[k]}' != '${values[k]}') ||
      event.data['repeat_until'] != values['repeat_until'];

  /// The form edits one occurrence; the series moves by the same distance.
  static Record applyToAll(
    CalendarOccurrence occurrence,
    Map<String, dynamic> values,
  ) {
    final event = occurrence.event;
    final start = parseWall(values['starts_at']),
        end = parseWall(values['ends_at']);
    final origin = parseWall(event.text('starts_at'));
    // Dates and clock move separately so switching all-day on stays at midnight.
    final day = addDays(
      wallDay(origin),
      wallDay(start).difference(wallDay(occurrence.start)).inDays,
    );
    final moved = day.add(start.difference(wallDay(start)));
    return event.patch({
      ...values,
      'starts_at': formatWall(moved),
      'ends_at': formatWall(moved.add(end.difference(start))),
      if (resetsExclusions(occurrence, values) ||
          values['repeat_freq'] == 'none')
        'excluded_dates': <String>[],
    });
  }

  Record _exclude(CalendarOccurrence o) => o.event.patch({
    'excluded_dates': {
      ...?(o.event.data['excluded_dates'] as List?),
      formatDay(o.start),
    }.toList(),
  });

  Future<void> create(Map<String, dynamic> values) =>
      repository.save(repository.create(Entity.calendarEvents, values));

  Future<void> updateAll(CalendarOccurrence o, Map<String, dynamic> values) =>
      repository.save(applyToAll(o, values));

  /// Skips the date and adds a standalone event in one atomic operation.
  Future<void> updateOne(CalendarOccurrence o, Map<String, dynamic> values) =>
      repository.saveBatch([
        _exclude(o),
        repository.create(Entity.calendarEvents, {
          ...values,
          'repeat_freq': 'none',
          'repeat_interval': 1,
          'repeat_weekdays': <int>[],
          'repeat_until': null,
          'excluded_dates': <String>[],
        }),
      ]);

  /// False when shifting every date by [days] would not keep the series whole:
  /// months differ in length, and a multi-week rule must stay within its weeks.
  static bool canMoveAll(CalendarOccurrence o, int days) {
    final event = o.event, start = parseWall(event.text('starts_at'));
    bool sameMonth(DateTime d) => addDays(d, days).month == d.month;
    switch (event.text('repeat_freq')) {
      case 'monthly' || 'yearly':
        return days.abs() < 31 && sameMonth(start) && sameMonth(o.start);
      case 'weekly' when event.data['repeat_interval'] != 1:
        return {
              for (final w in [
                start.weekday,
                ...event.data['repeat_weekdays'] as List,
              ])
                (((w as int) - 1 + days) / 7).floor(),
            }.length ==
            1;
      default:
        return true;
    }
  }

  /// Moves the whole series, including its skipped dates, by [days].
  Future<void> moveAll(CalendarOccurrence o, int days) {
    final event = o.event;
    String wall(String key) =>
        formatWall(addDays(parseWall(event.text(key)), days));
    String day(Object? value) =>
        formatDay(addDays(DateTime.parse('${value}T00:00:00Z'), days));
    final until = event.data['repeat_until'];
    return repository.save(
      event.patch({
        'starts_at': wall('starts_at'),
        'ends_at': wall('ends_at'),
        'repeat_weekdays': [
          for (final w in event.data['repeat_weekdays'] as List? ?? const [])
            ((w as int) - 1 + days) % 7 + 1,
        ]..sort(),
        'repeat_until': until == null ? null : day(until),
        'excluded_dates': [
          for (final d in event.data['excluded_dates'] as List? ?? const [])
            day(d),
        ],
      }),
    );
  }

  Future<void> moveOne(CalendarOccurrence o, int days) => updateOne(o, {
    for (final key in ['title', 'note', 'color', 'all_day'])
      key: o.event.data[key],
    'starts_at': formatWall(addDays(o.start, days)),
    'ends_at': formatWall(addDays(o.end, days)),
  });

  /// Keeps the note's clock time and only changes its day.
  Future<void> moveNote(Record note, DateTime day) {
    final at = note.date('reminder_at').toLocal();
    return repository.save(
      note.patch({
        'reminder_at': DateTime(
          day.year,
          day.month,
          day.day,
          at.hour,
          at.minute,
          at.second,
        ).toUtc().toIso8601String(),
      }),
    );
  }

  Future<void> deleteAll(CalendarOccurrence o) => repository.remove(o.event);
  Future<void> deleteOne(CalendarOccurrence o) => repository.save(_exclude(o));
}
