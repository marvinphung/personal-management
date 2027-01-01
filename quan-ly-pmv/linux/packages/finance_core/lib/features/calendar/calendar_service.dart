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

  Future<void> deleteAll(CalendarOccurrence o) => repository.remove(o.event);
  Future<void> deleteOne(CalendarOccurrence o) => repository.save(_exclude(o));
}
