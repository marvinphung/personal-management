import 'package:uuid/uuid.dart';
import '../../core/database/finance_repository.dart';
import '../../core/database/record.dart';
import 'calendar_models.dart';

class GoogleImportPlan {
  final List<Record> events;

  /// Recurring titles copied as separate events because PMV has no such rule.
  final List<String> expanded;

  /// Rows that could not be read at all.
  final List<String> failed;
  final int alreadyImported;
  GoogleImportPlan(
    this.events,
    this.expanded,
    this.failed,
    this.alreadyImported,
  );
}

String _id(String key) =>
    const Uuid().v5(Namespace.url.value, 'pmv:google-calendar:$key');

DateTime _wall(int ms, bool allDay) =>
    toWall(DateTime.fromMillisecondsSinceEpoch(ms, isUtc: allDay));

String _key(Map<String, dynamic> row) => '${row['syncId'] ?? row['id']}';

Duration? _duration(String? value) {
  final m = RegExp(
    r'^P(?:(\d+)W)?(?:(\d+)D)?(?:T?(?:(\d+)H)?(?:(\d+)M)?(?:(\d+)S)?)?$',
  ).firstMatch(value ?? '');
  if (m == null) return null;
  int n(int i) => int.parse(m[i] ?? '0');
  return Duration(
    days: n(1) * 7 + n(2),
    hours: n(3),
    minutes: n(4),
    seconds: n(5),
  );
}

/// Closest PMV palette entry to a Google display color.
String nearestColor(int value) {
  int distance(int other) {
    var total = 0;
    for (final shift in [16, 8, 0]) {
      final d = ((value >> shift) & 255) - ((other >> shift) & 255);
      total += d * d;
    }
    return total;
  }

  return eventColors.entries
      .reduce((a, b) => distance(a.value.$2) <= distance(b.value.$2) ? a : b)
      .key;
}

/// Maps a simple RRULE to PMV fields; null when PMV cannot express it exactly.
Map<String, dynamic>? mapRule(String rule, DateTime start, bool allDay) {
  final parts = <String, String>{};
  for (final p in rule.trim().split(';').where((p) => p.isNotEmpty)) {
    final i = p.indexOf('=');
    if (i < 0) return null;
    parts[p.substring(0, i).toUpperCase()] = p.substring(i + 1).toUpperCase();
  }
  final freq = parts.remove('FREQ')?.toLowerCase();
  if (freq == null || freq == 'none' || !repeatFrequencies.contains(freq)) {
    return null;
  }
  final interval = int.tryParse(parts.remove('INTERVAL') ?? '1');
  if (interval == null || interval < 1 || interval > 999) return null;
  final until = parts.remove('UNTIL'), count = parts.remove('COUNT');
  final weekStart = parts.remove('WKST') ?? 'MO';
  var weekdays = <int>[];
  if (freq == 'weekly') {
    const names = ['MO', 'TU', 'WE', 'TH', 'FR', 'SA', 'SU'];
    final by = parts.remove('BYDAY');
    weekdays = by == null
        ? [start.weekday]
        : [for (final d in by.split(',')) names.indexOf(d) + 1];
    weekdays = weekdays.toSet().toList()..sort();
    if (weekdays.contains(0) || !weekdays.contains(start.weekday)) return null;
    if (interval > 1 && weekStart != 'MO' && weekdays.length > 1) return null;
  }
  if (freq == 'monthly' || freq == 'yearly') {
    final day = parts.remove('BYMONTHDAY');
    if (day != null && day != '${start.day}') return null;
    if (freq == 'yearly') {
      final month = parts.remove('BYMONTH');
      if (month != null && month != '${start.month}') return null;
    }
  }
  if (parts.isNotEmpty || (until != null && count != null)) return null;

  final values = <String, dynamic>{
    'repeat_freq': freq,
    'repeat_interval': interval,
    'repeat_weekdays': weekdays,
    'repeat_until': null,
  };
  if (until != null) {
    final stamp = _ruleDate(until);
    if (stamp == null) return null;
    var last = wallDay(stamp);
    // UNTIL is an instant for timed events: an earlier clock excludes that day.
    if (!allDay &&
        until.contains('T') &&
        stamp.difference(last) < start.difference(wallDay(start))) {
      last = addDays(last, -1);
    }
    if (last.isBefore(wallDay(start))) return null;
    values['repeat_until'] = formatDay(last);
  }
  if (count != null) {
    final total = int.tryParse(count);
    if (total == null || total < 1 || total > 5000) return null;
    final probe = Record.create(Entity.calendarEvents, '', {
      ...values,
      'starts_at': formatWall(start),
      'ends_at': formatWall(start),
    });
    // Skipped months do not consume COUNT, so widen until enough are found.
    for (var years = 1; years <= 400; years *= 2) {
      final found = expandEvent(
        probe,
        wallDay(start),
        DateTime.utc(start.year + years, start.month, start.day),
      );
      if (found.length >= total) {
        values['repeat_until'] = formatDay(found[total - 1].start);
        return values;
      }
    }
    return null;
  }
  return values;
}

/// Reads 20270105, 20270105T090000 or 20270105T020000Z as wall time.
DateTime? _ruleDate(String value) {
  final m = RegExp(
    r'^(\d{4})(\d\d)(\d\d)(?:T(\d\d)(\d\d)(\d\d)(Z)?)?$',
  ).firstMatch(value);
  if (m == null) return null;
  int n(int i) => int.parse(m[i] ?? '0');
  final v = DateTime.utc(n(1), n(2), n(3), n(4), n(5), n(6));
  return m[7] == null ? v : toWall(v.toLocal());
}

/// Builds new events without writing. [instances] covers the expansion window.
Future<GoogleImportPlan> planGoogleImport(
  FinanceRepository repository,
  List<Map<String, dynamic>> rows,
  List<Map<String, dynamic>> instances,
) async {
  final events = <Record>[], expanded = <String>[], failed = <String>[];
  final skipped = <String, Set<String>>{};
  for (final row in rows) {
    final time = row['originalTime'] as int?;
    if (time == null) continue;
    final day = formatDay(_wall(time, row['allDay'] == true));
    for (final key in [row['originalSyncId'], row['originalId']]) {
      if (key != null) (skipped['$key'] ??= {}).add(day);
    }
  }
  var existing = 0;
  Future<void> add(String key, Map<String, dynamic> values) async {
    final id = _id(key);
    // Deleted rows are still stored locally, so they are never resurrected.
    if (await repository.db.get(Entity.calendarEvents, id) != null) {
      existing++;
      return;
    }
    if (events.any((e) => e.id == id)) return;
    events.add(repository.create(Entity.calendarEvents, values, id: id));
  }

  for (final row in rows) {
    if (row['cancelled'] == true) continue;
    var title = '${row['title'] ?? ''}'.trim();
    if (title.isEmpty) title = '(Không có tiêu đề)';
    if (title.length > 500) title = title.substring(0, 500);
    final allDay = row['allDay'] == true, startMs = row['start'] as int?;
    if (startMs == null) {
      failed.add(title);
      continue;
    }
    final start = _wall(startMs, allDay);
    final recurring =
        '${row['rrule'] ?? ''}'.isNotEmpty ||
        '${row['rdate'] ?? ''}'.isNotEmpty;
    final length = row['end'] != null
        ? _wall(row['end'] as int, allDay).difference(start)
        : _duration(row['duration'] as String?);
    if (length == null || length.isNegative) {
      failed.add(title);
      continue;
    }
    Map<String, dynamic> values(DateTime a, Duration d) {
      final first = allDay ? wallDay(a) : a;
      final days = d.inDays < 1 ? 1 : d.inDays;
      return {
        'title': title,
        'note': '${row['note'] ?? ''}'.trim().isEmpty ? null : row['note'],
        'color': nearestColor(row['color'] as int? ?? 0),
        'all_day': allDay,
        'starts_at': formatWall(first),
        'ends_at': formatWall(allDay ? addDays(first, days) : first.add(d)),
      };
    }

    final key = _key(row);
    if (!recurring) {
      await add(key, values(start, length));
      continue;
    }
    final simple =
        '${row['rdate'] ?? ''}'.isEmpty &&
        '${row['exrule'] ?? ''}'.isEmpty &&
        (allDay || row['sameZone'] == true);
    final rule = simple ? mapRule('${row['rrule']}', start, allDay) : null;
    if (rule != null) {
      final excluded = {...?skipped[key], ...?skipped['${row['id']}']};
      for (final m in RegExp(
        r'\d{8}(?:T\d{6}Z?)?',
      ).allMatches('${row['exdate'] ?? ''}')) {
        final stamp = allDay ? m[0]!.substring(0, 8) : m[0]!;
        excluded.add(formatDay(_ruleDate(stamp)!));
      }
      await add(key, {
        ...values(start, length),
        ...rule,
        'excluded_dates': excluded.toList()..sort(),
      });
    } else {
      expanded.add(title);
      for (final i in instances.where((i) => i['id'] == row['id'])) {
        final begin = i['dtStart'] as int;
        final a = _wall(begin, allDay);
        await add(
          '$key:$begin',
          values(a, _wall(i['dtEnd'] as int, allDay).difference(a)),
        );
      }
    }
  }
  return GoogleImportPlan(events, expanded, failed, existing);
}

/// The sync RPC accepts at most 100 rows per operation.
Future<void> saveGoogleImport(
  FinanceRepository repository,
  GoogleImportPlan plan,
) async {
  for (var i = 0; i < plan.events.length; i += 100) {
    await repository.saveBatch(plan.events.skip(i).take(100).toList());
  }
}
